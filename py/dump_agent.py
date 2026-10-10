import argparse
import json
import os
from agent import Agent, DEFAULT

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--steps", type=int, default=300)
    ap.add_argument("--set", default="{}")
    ap.add_argument("--out", default=os.path.join(ROOT, "sim", "agent_trace.txt"))
    a = ap.parse_args()
    ag = Agent(dict(DEFAULT, **json.loads(a.set)), trace=True)
    ag.run(steps=a.steps)
    with open(a.out, "w", newline="\n") as f:
        for row in ag.trace:
            f.write(" ".join(str(int(v)) for v in row) + "\n")
    print(a.out, len(ag.trace), "steps, episodes:", ag.lengths[0])


if __name__ == "__main__":
    main()
