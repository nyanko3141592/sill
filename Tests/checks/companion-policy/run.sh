#!/bin/bash
# CompanionPolicy (iOSClient/CompanionPolicy.swift; SPEC-companion.md): outgoing kind whitelist,
# incoming drop list, active-source header labels, keyboard overlap/compression and trackpad span.
#   Tests/checks/companion-policy/run.sh   compile and run the check
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
python3 "$here/../module.py" "$name" "$root" "$out/check"
