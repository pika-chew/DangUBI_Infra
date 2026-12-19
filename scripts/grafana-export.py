#!/usr/bin/env python3
"""Grafana 화면에서 만든 대시보드를 Git 프로비저닝용 JSON으로 내보낸다.

대시보드는 폴더별 하위 폴더에 <uid>.json으로 저장한다 (Grafana가 폴더 구조를 그대로 폴더로 만든다).
함께 확인할 것도 출력한다: 프로비저닝되지 않은 데이터소스, 라이브러리 패널 수.

사용 (모니터링 VM에 접근할 수 있는 곳, 예: jenkins-vm):
  GRAFANA_PASSWORD='<admin 비밀번호>' python3 scripts/grafana-export.py \
      http://10.20.0.142:3000 ansible/roles/monitoring/files/grafana/provisioning/dashboards/json

표준 라이브러리만 쓴다. 비밀번호는 환경변수로만 받는다 (셸 기록에 남지 않게 하려면 read -s로 넣는다).
"""
import base64
import json
import os
import re
import sys
import urllib.request

# 프로비저닝 파일에 들어가면 안 되거나 Grafana가 다시 채우는 값
DROP_KEYS = ("id", "version")


def api(base, path, auth):
    req = urllib.request.Request(base.rstrip("/") + path, headers={"Authorization": auth})
    with urllib.request.urlopen(req, timeout=30) as res:
        return json.load(res)


def safe_dir(name):
    # 폴더 이름은 그대로 두되 경로 구분자만 바꾼다
    return re.sub(r"[\\/]", "_", name).strip() or "General"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    base, out = sys.argv[1], sys.argv[2]
    user = os.environ.get("GRAFANA_USER", "admin")
    password = os.environ.get("GRAFANA_PASSWORD")
    if not password:
        sys.exit("GRAFANA_PASSWORD 환경변수가 없습니다.")
    auth = "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode()

    found = api(base, "/api/search?type=dash-db&limit=5000", auth)
    os.makedirs(out, exist_ok=True)
    print(f"대시보드 {len(found)}개")
    for item in found:
        data = api(base, f"/api/dashboards/uid/{item['uid']}", auth)
        dash, meta = data["dashboard"], data["meta"]
        for k in DROP_KEYS:
            dash.pop(k, None)
        folder = safe_dir(meta.get("folderTitle") or "General")
        # General 폴더(최상위)에 있던 대시보드는 out 바로 아래에 둔다
        target = out if folder == "General" else os.path.join(out, folder)
        os.makedirs(target, exist_ok=True)
        path = os.path.join(target, f"{dash['uid']}.json")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            json.dump(dash, f, ensure_ascii=False, indent=2)
            f.write("\n")
        flag = " (이미 프로비저닝됨)" if meta.get("provisioned") else ""
        print(f"  {folder} / {dash.get('title')}  ->  {path}{flag}")

    print("\n프로비저닝되지 않은 데이터소스 (다른 VM에 없으므로 파일로 옮겨야 함):")
    for ds in api(base, "/api/datasources", auth):
        if not ds.get("readOnly"):
            print(f"  name={ds['name']}  uid={ds['uid']}  type={ds['type']}")

    libs = api(base, "/api/library-elements?perPage=1000", auth)
    count = libs.get("result", {}).get("totalCount", 0)
    print(f"\n라이브러리 패널: {count}개" + ("  <- 대시보드가 참조하면 따로 옮겨야 함" if count else ""))


if __name__ == "__main__":
    main()
