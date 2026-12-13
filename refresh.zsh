#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
exec python3 -B - <<'PY'
import base64
import json
import os
import struct
import tempfile
import time
import tomllib
import urllib.parse
import urllib.request
from pathlib import Path

gecko = "https://api.coingecko.com/api/v3"
solana = os.getenv("SOLANA_RPC", "https://api.mainnet-beta.solana.com")
programs = {
    "Spl": "SPoo1Ku8WFXoNDMHPsrGSTSG1Y47rzgn41SLUNakuHy",
    "SanctumSpl": "SP12tWFxD9oJsVWNavTTBZvMbA6gkAmxtVgxdqvyvhY",
    "SanctumSplMulti": "SPMBzsVUuoHA4Jm6KunbsotaahvVikZs1JyTW6iJvbn",
}
def fetch(url, payload=None):
    headers = {"User-Agent":"StakeGap/1.0", "Content-Type":"application/json"}
    body = json.dumps(payload).encode() if payload else None
    req = urllib.request.Request(url, data=body, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as response:
        return response.read()

def rpc(method, params):
    result = json.loads(fetch(solana, dict(jsonrpc="2.0", id=1, method=method, params=params)))
    if "error" in result:
        raise RuntimeError(result["error"]["message"])
    return result["result"]

def save(path, content):
    with tempfile.NamedTemporaryFile("w", dir=".", delete=False) as out:
        out.write(content)
    os.replace(out.name, path)

def registry():
    cached = Path("pools.json")
    if cached.exists():
        return json.loads(cached.read_bytes())
    source = "https://raw.githubusercontent.com/igneous-labs/sanctum-lst-list/master/sanctum-lst-list.toml"
    tokens = tomllib.loads(fetch(source).decode())["sanctum_lst_list"]
    listings = json.loads(fetch(gecko+"/coins/list?include_platform=true"))
    ids = {row["platforms"]["solana"]:row["id"] for row in listings if row["platforms"].get("solana")}
    rows = [dict(id=ids[t["mint"]], mint=t["mint"], symbol=t["symbol"], pool=t["pool"]["pool"],
                 program=t["pool"]["program"]) for t in tokens if t["decimals"] == 9
            and t["mint"] in ids and t["pool"]["program"] in programs]
    if not 1 <= len(rows) <= 50:
        raise ValueError("Choose 1 to 50 pools for one RPC batch")
    save(cached, json.dumps(rows, indent=2)+"\n")
    return rows

def address(raw):
    alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
    n = int.from_bytes(raw, "big")
    digits = ""
    while n:
        n, rem = divmod(n, 58)
        digits = alphabet[rem]+digits
    return "1"*(len(raw)-len(raw.lstrip(b"\0")))+digits

def decode(row, account, mint, epoch):
    if not account or not mint or account["owner"] != programs[row["program"]]:
        raise ValueError("Pool unavailable or program changed")
    raw = base64.b64decode(account["data"][0])
    token = base64.b64decode(mint["data"][0])
    if raw[0] != 1 or address(raw[162:194]) != row["mint"] or address(raw[226:258]) != mint["owner"]:
        raise ValueError("Mint or program mismatch")
    total, supply, updated = struct.unpack_from("<QQQ", raw, 258)
    if updated != epoch or not min(total, supply):
        raise ValueError("Pool empty or behind epoch")
    if token[44:46] != bytes([9,1]) or struct.unpack_from("<Q", token, 36)[0] != supply:
        raise ValueError("Mint supply or precision mismatch")
    # Borsh FutureEpoch<Fee>, then two optional validator addresses.
    pos = 346
    for width, maximum in [(16,2),(32,1),(32,1)]:
        if raw[pos] > maximum:
            raise ValueError("Unknown pool layout")
        pos += 1 + (width if raw[pos] else 0)
    denominator, numerator = struct.unpack_from("<QQ", raw, pos+16)
    if numerator > denominator:
        raise ValueError("Invalid stake withdrawal fee")
    return dict(total=str(total), supply=str(supply), fee=str(numerator), divisor=str(denominator or 1))

rows = registry()
query = urllib.parse.urlencode(dict(ids=",".join(["solana"]+[r["id"] for r in rows]),
             vs_currencies="sol,usd", include_last_updated_at="true", include_24hr_vol="true"))
prices = json.loads(fetch(gecko+"/simple/price?"+query))
keys = [r["pool"] for r in rows]+[r["mint"] for r in rows]
accounts = rpc("getMultipleAccounts", [keys,dict(encoding="base64",commitment="finalized")])
slot = accounts["context"]["slot"]
info = rpc("getEpochInfo", [dict(commitment="finalized",minContextSlot=slot)])
if slot < info["absoluteSlot"] - info["slotIndex"]:
    raise RuntimeError("Epoch transition, refresh again")
stamp = int(time.time())
def recent(mark):
    return mark.get("sol",0) > 0 and -30 <= stamp-mark.get("last_updated_at",0) <= 900

sol = prices["solana"]
if not recent(sol) or not sol.get("usd"):
    raise RuntimeError("Missing fresh SOL price")
active, skipped = [], []
for i,row in enumerate(rows):
    try:
        pool = decode(row, accounts["value"][i], accounts["value"][i+len(rows)], info["epoch"])
        mark = prices.get(row["id"],{})
        if not recent(mark):
            raise ValueError("Missing mark or older than 15 minutes")
        active.append(dict(**row, **pool, price=mark["sol"], volume=mark.get("usd_24h_vol") or 0,
                           asof=mark["last_updated_at"]))
    except (ValueError, IndexError, struct.error) as err:
        skipped.append([row["symbol"],str(err)])
if not active:
    raise RuntimeError("No eligible pools")
snapshot = dict(stamp=stamp, slot=slot, epoch=info["epoch"], usd=sol["usd"], rows=active, skipped=skipped)
save("snapshot.js","const snapshot = "+json.dumps(snapshot,indent=2)+";\n")
print(len(active),"verified pools at slot",slot, "excluded",skipped)
PY
