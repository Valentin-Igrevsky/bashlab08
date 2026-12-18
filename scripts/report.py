"""Refresh baseline totals without overwriting the maintained final report."""
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RISK_LEVELS = ("High", "Medium", "Low", "Informational")


def summarize(phase):
    report = json.loads((ROOT / f"dast/reports/{phase}/zap-report.json").read_text())
    alerts = [alert for site in report["site"] for alert in site["alerts"]]
    return {
        "types": len(alerts),
        "instances": sum(len(alert["instances"]) for alert in alerts),
        "by_risk": {
            risk: sum(alert["riskdesc"].split(" (")[0] == risk for alert in alerts)
            for risk in RISK_LEVELS
        },
    }


def main():
    summary = {phase: summarize(phase) for phase in ("before", "after")}
    target = ROOT / "evidence/summary.json"
    target.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")
    print("Updated evidence/summary.json; report-lab08.md is maintained separately.")


if __name__ == "__main__":
    main()
