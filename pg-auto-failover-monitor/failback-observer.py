"""Observe the PostgreSQL conditions for a guarded Authentik failback."""

import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import time

STABILITY_SECONDS = 300
POLL_SECONDS = 5
MAX_SAMPLE_GAP = 9
SOCKET_DIRECTORY = "/var/run/postgresql"
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,62}")
HOST = re.compile(r"[A-Za-z0-9:][A-Za-z0-9.:-]{0,252}")


@dataclass
class StabilityWindow:
    episode: tuple | None = None
    started: float = 0
    last: float = 0

    def observe(self, episode: tuple | None, now: float) -> str:
        if episode is None:
            self.episode = None
            return "waiting"
        if episode != self.episode or not 0 <= now - self.last <= MAX_SAMPLE_GAP:
            self.episode = episode
            self.started = now
        self.last = now
        return "eligible" if now - self.started >= STABILITY_SECONDS else "tracking"


def monitor_query(formation: str, preferred: str, peer: str, episode: tuple | None = None) -> str:
    sql = Path(__file__).with_name("failback-sample.sql")
    read_only = "on" if episode is None else "off"
    env = {
        **os.environ,
        "PGCONNECT_TIMEOUT": "2",
        "PGOPTIONS": f"-c statement_timeout=2500 -c lock_timeout=1500 -c default_transaction_read_only={read_only}",
    }
    return subprocess.run(
        [
            "psql", "-XAtw", "-v", "ON_ERROR_STOP=1",
            "-h", SOCKET_DIRECTORY, "-p", "5432", "-U", "pgaf", "-d", "pg_auto_failover",
            "-v", f"formation={formation}", "-v", f"preferred={preferred}", "-v", f"peer={peer}",
            "-v", f"apply={'false' if episode is None else 'true'}",
            "-v", f"episode={json.dumps(episode)}", "-f", str(sql),
        ],
        env=env, capture_output=True, text=True, timeout=4, check=True,
    ).stdout.strip()


def monitor_sample(formation: str, preferred: str, peer: str) -> tuple | None:
    try:
        sample = monitor_query(formation, preferred, peer)
        if not sample:
            return None
        row = json.loads(sample)
        host, port = row["host"], row["port"]
        if not HOST.fullmatch(host) or not isinstance(port, int) or not 1 <= port <= 65535:
            return None
        subprocess.run(
            [
                "pg_isready", "--quiet", "--timeout=2", f"--host={host}", f"--port={port}",
                "--username=pgautofailover_monitor", "--dbname=postgres",
            ],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=3, check=True,
        )
        return tuple(row["episode"])
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        return None


def request_promotion(formation: str, preferred: str, peer: str, episode: tuple) -> str:
    try:
        result = monitor_query(formation, preferred, peer, episode)
    except (OSError, subprocess.SubprocessError):
        return "promotion outcome unknown; inspect the monitor before requesting another promotion"
    if result == "true":
        return "monitor accepted promotion of the preferred node"
    return "promotion skipped because the eligible episode changed or the preferred node already leads"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--formation", required=True)
    parser.add_argument("--preferred", required=True)
    parser.add_argument("--peer", required=True)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    if any(not NAME.fullmatch(value) for value in (args.formation, args.preferred, args.peer)):
        parser.error("formation and node names must be nonempty monitor identifiers")
    if args.preferred == args.peer:
        parser.error("the preferred and peer node names must differ")

    messages = {
        "waiting": "waiting for a fresh, healthy and synchronized pair",
        "tracking": "tracking the five-minute stability window",
        "eligible": "PostgreSQL stability window satisfied",
    }
    window = StabilityWindow()
    previous = None
    attempted_episode = None
    while True:
        episode = monitor_sample(args.formation, args.preferred, args.peer)
        state = window.observe(episode, time.clock_gettime(time.CLOCK_BOOTTIME))
        if state != previous:
            print(f"failback observer ({args.formation}): {messages[state]}", flush=True)
            previous = state
        if args.apply and state == "eligible" and episode is not None and episode != attempted_episode:
            attempted_episode = episode
            result = request_promotion(args.formation, args.preferred, args.peer, episode)
            print(f"failback observer ({args.formation}): {result}", flush=True)
        time.sleep(POLL_SECONDS)


if __name__ == "__main__":
    main()
