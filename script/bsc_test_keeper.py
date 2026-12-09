"""Build a read-only Keeper configuration from a BSC test deployment manifest."""
import argparse
import json
from pathlib import Path

from keeper.config import parse_config


def build(manifest, rpc, caller):
    if manifest["profile"] != "BSC-TEST-FIXTURE" or manifest["chainId"] not in (97, 31337):
        raise ValueError("expected local Anvil or BSC testnet deployment")
    controller = manifest["controller"]
    prefix = f".keeper/bsc-{manifest['chainId']}-{controller.lower()}"
    config = {
        "schemaVersion": 1, "chainId": manifest["chainId"], "readRpcUrls": [rpc],
        "from": caller, "contracts": {"controller": controller, "juniorVault": manifest["jrVault"],
                                     "seniorVault": manifest["srVault"], "usdVault": manifest["usdVault"]},
        "submissionMode": "disabled", "live": False, "submitRpcUrl": None,
        "deployment": {"id": prefix.split("/")[-1], "attestations": {}},
        "stateFile": prefix + "/state.json",
        "observability": {"healthFile": prefix + "/health.json", "metricsFile": prefix + "/metrics.prom",
                          "alertsFile": prefix + "/alerts.jsonl"},
    }
    parse_config(config)
    return config


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ("manifest", "rpc", "caller"):
        parser.add_argument("--" + key, required=True)
    args = parser.parse_args()
    print(json.dumps(build(json.loads(Path(args.manifest).read_text()), args.rpc, args.caller), indent=2))
