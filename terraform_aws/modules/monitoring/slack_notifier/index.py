"""CloudWatch 알람(SNS) → data-pipeline Slack 채널.

발생 메시지
  ⚠️ SQS                                  ← 서비스명 (첨부 제목)
  ──────────────
  *SQS 적체 (수집 워커 지연)* : SQS에 5분 넘게 대기하는 메시지가 있습니다   ← 부제목 + 내용
  • *현재값* : 412초 (기준 300초 초과)          ← 건수형은 "최근 1분 3건 (기준 0건 초과)"
  • *조치* : 프라이빗 수집 워커 Pod 상태·로그 확인
  12-15 10:00 KST · `WARNING` · `ubi-dev-ingestion` · 알람 보기
Slack은 첨부 본문이 5줄을 넘으면 "자세히 표시"로 접으므로 본문을 5줄로 맞춘다(내용을 부제목 옆에 둔 이유).
해결 메시지(send_resolved = true인 상태형 알람만)
  ✅ SQS / 구분선 / *부제목* · 해결 / 메타 줄

알람별 문구는 Terraform이 만든 alarm_meta.json(같은 zip)에서 읽는다.
판단은 CloudWatch가 하고 이 함수는 메시지만 만들므로, 프라이빗 장애와 상관없이 알림이 온다.
"""

import json
import os
import re
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

import boto3

KST = timezone(timedelta(hours=9))
DIVIDER = "─" * 14
EMOJI = {"critical": "🚨", "warning": "⚠️"}
COLOR = {"critical": "danger", "warning": "warning"}
COMPARISON = {
    "GreaterThanThreshold": "초과",
    "GreaterThanOrEqualToThreshold": "이상",
    "LessThanThreshold": "미만",
    "LessThanOrEqualToThreshold": "이하",
}
# "1 datapoint [12.0 (14/12/26 05:00:00)] was less than ..." 에서 12.0
REASON_VALUE = re.compile(r"\[(-?[\d.]+(?:E-?\d+)?) \(")
LOGS_QUERY = "fields @timestamp, @message\n| sort @timestamp desc\n| limit 100"

with open(os.path.join(os.path.dirname(__file__), "alarm_meta.json"), encoding="utf-8") as f:
    ALARM_META = json.load(f)
_webhook_url = None


def _webhook():
    # 웹훅 URL은 Terraform state에 남지 않도록 SSM SecureString에 두고 실행 중에만 읽는다.
    global _webhook_url
    if _webhook_url is None:
        ssm = boto3.client("ssm")
        _webhook_url = ssm.get_parameter(Name=os.environ["WEBHOOK_PARAMETER"], WithDecryption=True)["Parameter"]["Value"]
    return _webhook_url


def _kst(iso):
    # StateChangeTime 예: 2026-12-14T05:00:12.345+0000
    return datetime.strptime(iso[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc).astimezone(KST)


def _number(value, unit):
    if unit == "%":
        return f"{value:.2f}%"
    return f"{value:,.0f}{unit}"


def _console(region):
    return f"https://{region}.console.aws.amazon.com/cloudwatch/home?region={region}"


def _alarm_url(region, name):
    return f"{_console(region)}#alarmsV2:alarm/{urllib.parse.quote(name, safe='')}"


def _console_escape(text):
    # 콘솔 Logs Insights URL은 영숫자와 -_. 외의 문자를 *XX(16진수)로 쓴다.
    return "".join(c if c.isalnum() or c in "-_." else f"*{ord(c):02x}" for c in text)


def _logs_url(region, log_group):
    # 최근 30분 로그를 최신순으로 보는 Logs Insights 쿼리
    detail = (
        "~(end~0~start~-1800~timeType~'RELATIVE~unit~'seconds"
        f"~editorString~'{_console_escape(LOGS_QUERY)}~source~(~'{_console_escape(log_group)}))"
    )
    return f"{_console(region)}#logsV2:logs-insights$3FqueryDetail$3D{detail}"


def _meta_line(meta, changed, link):
    severity = meta.get("severity", "warning").upper()
    parts = [f"{changed:%m-%d %H:%M} KST", f"`{severity}`"]
    if meta.get("target"):
        parts.append(f"`{meta['target']}`")
    parts.append(link)
    return " · ".join(parts)


def build_message(alarm):
    """CloudWatch 알람 SNS 메시지로 Slack 메시지를 만든다. 보내지 않을 상태 변화면 None."""
    state, old_state = alarm["NewStateValue"], alarm.get("OldStateValue")
    # 생성 직후(INSUFFICIENT_DATA → OK)처럼 울린 적 없는 OK는 Alertmanager와 같게 보내지 않는다.
    if state == "OK" and old_state != "ALARM":
        return None
    if state not in ("ALARM", "OK"):
        return None

    meta = ALARM_META.get(alarm["AlarmName"], {})
    # 1분 건수 알람은 다음 1분에 바로 OK가 되므로 해결 메시지를 보내지 않는다(Alertmanager type: event와 같음).
    if state == "OK" and not meta.get("send_resolved", True):
        return None

    region = alarm["AlarmArn"].split(":")[3]
    service = meta.get("service", "AWS")
    title = meta.get("title", alarm["AlarmName"])
    severity = meta.get("severity", "warning")
    changed = _kst(alarm["StateChangeTime"])
    if meta.get("log_group"):
        link = f"<{_logs_url(region, meta['log_group'])}|로그 보기>"
    else:
        link = f"<{_alarm_url(region, alarm['AlarmName'])}|알람 보기>"

    if state == "OK":
        lines = [DIVIDER, f"*{title}* · 해결", _meta_line(meta, changed, link)]
        return _payload("good", f"✅ {service}", lines)

    unit = meta.get("unit", "")
    scale = meta.get("value_scale", 1)  # 밀리초 지표를 초로 보여줄 때 1000
    trigger = alarm.get("Trigger", {})
    match = REASON_VALUE.search(alarm.get("NewStateReason", ""))
    current = _number(float(match.group(1)) / scale, unit) if match else "데이터 없음"

    summary = meta.get("summary") or alarm.get("AlarmDescription") or alarm["AlarmName"]
    # 본문이 5줄을 넘으면 Slack이 접으므로 내용은 부제목 옆에 굵지 않게 둔다.
    lines = [DIVIDER, f"*{title}* : {summary}"]
    # value_label은 건수형의 집계 기간("최근 1분")이다. 상태형은 비워 값만 보인다.
    value = f"{meta.get('value_label', '')} {current}".strip()
    if "Threshold" in trigger:
        comparison = COMPARISON.get(trigger.get("ComparisonOperator"), "")
        value += f" (기준 {_number(float(trigger['Threshold']) / scale, unit)} {comparison})"
    lines.append(f"• *현재값* : {value}")
    if meta.get("action"):
        lines.append(f"• *조치* : {meta['action']}")
    lines.append(_meta_line(meta, changed, link))
    return _payload(COLOR.get(severity, "warning"), f"{EMOJI.get(severity, '📢')} {service}", lines)


def _payload(color, title, lines):
    return {"attachments": [{"color": color, "title": title, "text": "\n".join(lines), "mrkdwn_in": ["text"]}]}


def _post(payload):
    request = urllib.request.Request(
        _webhook(),
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=5) as response:
        response.read()


def handler(event, _context):
    # 실패하면 예외를 그대로 올려 Lambda 비동기 재시도와 Errors 지표(전달 실패 알람)에 맡긴다.
    for record in event["Records"]:
        alarm = json.loads(record["Sns"]["Message"])
        payload = build_message(alarm)
        if payload is None:
            print(json.dumps({"skipped": alarm.get("AlarmName"), "state": alarm.get("NewStateValue")}))
            continue
        _post(payload)
        print(json.dumps({"sent": alarm["AlarmName"], "state": alarm["NewStateValue"]}))
