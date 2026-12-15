"""CloudWatch 알람(SNS) → data-pipeline Slack 채널.

프라이빗 Alertmanager의 data-pipeline 알림(slack.tmpl.j2의 dangubi.dp.*)과 같은 모양으로 보낸다.
  발생: ⚠️ 제목 / - 설명 / - 현재값 (기준) / - HH:MM 발생 / 링크 1개
  해결: ✅ 제목 · 해결 / - HH:MM 해결 / 링크 1개 (send_resolved = false인 1분 건수 알람은 보내지 않음)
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
EMOJI = {"critical": "🚨", "warning": "⚠️"}
COLOR = {"critical": "danger", "warning": "warning"}
OPERATOR = {
    "GreaterThanThreshold": ">",
    "GreaterThanOrEqualToThreshold": "≥",
    "LessThanThreshold": "<",
    "LessThanOrEqualToThreshold": "≤",
}
# "1 datapoint [12.0 (14/12/26 05:00:00)] was less than ..." 에서 12.0
REASON_VALUE = re.compile(r"\[(-?[\d.]+(?:E-?\d+)?) \(")

ALARM_META = json.loads(os.environ.get("ALARM_META", "{}"))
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


def _console_url(alarm):
    region = alarm["AlarmArn"].split(":")[3]
    name = urllib.parse.quote(alarm["AlarmName"], safe="")
    return f"https://{region}.console.aws.amazon.com/cloudwatch/home?region={region}#alarmsV2:alarm/{name}"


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
    title = meta.get("title", alarm["AlarmName"])
    severity = meta.get("severity", "warning")
    unit = meta.get("unit", "")
    scale = meta.get("value_scale", 1)  # 밀리초 지표를 초로 보여줄 때 1000
    changed = _kst(alarm["StateChangeTime"])
    link = f"<{_console_url(alarm)}|CloudWatch 알람 보기>"

    if state == "OK":
        return {
            "attachments": [{
                "color": "good",
                "title": f"✅ {title} · 해결",
                "text": f"- {changed:%H:%M} 해결\n{link}",
                "mrkdwn_in": ["text"],
            }]
        }

    trigger = alarm.get("Trigger", {})
    match = REASON_VALUE.search(alarm.get("NewStateReason", ""))
    current = f"*{_number(float(match.group(1)) / scale, unit)}*" if match else "*데이터 없음*"
    lines = [f"- {alarm.get('AlarmDescription') or alarm['AlarmName']}"]
    if "Threshold" in trigger:
        operator = OPERATOR.get(trigger.get("ComparisonOperator"), "")
        label = meta.get("value_label", "현재 값")
        lines.append(f"- {label} {current} (기준 {operator} {_number(float(trigger['Threshold']) / scale, unit)})")
    lines.append(f"- {changed:%H:%M} 발생")
    return {
        "attachments": [{
            "color": COLOR.get(severity, "warning"),
            "title": f"{EMOJI.get(severity, '📢')} {title}",
            "text": "\n".join(lines) + f"\n{link}",
            "mrkdwn_in": ["text"],
        }]
    }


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
