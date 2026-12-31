#!/usr/bin/env python3
# FILE: squidreports/domain-suffixes-build.py
"""
Public Suffix List builder for proxymon
"""

# Called by domain-suffixes-update.sh: validates the downloaded PSL (argv 1),
# writes domain-suffixes.txt (argv 2) and prints the number of rules.

import re
import sys
from pathlib import Path

try:
    text = Path(sys.argv[1]).read_text(encoding="utf-8")
    markers = [
        "// ===BEGIN ICANN DOMAINS===",
        "// ===END ICANN DOMAINS===",
        "// ===BEGIN PRIVATE DOMAINS===",
        "// ===END PRIVATE DOMAINS===",
    ]
    positions = [text.find(marker) for marker in markers]
    if any(position < 0 for position in positions) or positions != sorted(positions):
        sys.exit("PSL download lacks complete section markers")
    version = re.search(r"^// VERSION: ([0-9_-]+UTC)$", text, re.MULTILINE)
    commit = re.search(r"^// COMMIT: ([0-9a-f]{40})$", text, re.MULTILINE)
    if not version or not commit:
        sys.exit("PSL download lacks valid version metadata")
    rules = set()
    section_rules = {"ICANN": 0, "PRIVATE": 0}
    section = None
    for number, line in enumerate(text.splitlines(), 1):
        if line == markers[0]:
            section = "ICANN"
        elif line == markers[2]:
            section = "PRIVATE"
        elif line in (markers[1], markers[3]):
            section = None
        if not line.strip() or line.startswith("//"):
            continue
        if section is None:
            sys.exit("PSL rule appears outside its section")
        rule = line.split()[0]
        prefix = "!" if rule.startswith("!") else "*." if rule.startswith("*.") else ""
        domain = rule[len(prefix):]
        try:
            domain = domain.encode("idna").decode("ascii").lower()
        except UnicodeError:
            sys.exit(f"PSL rule has invalid IDN at line {number}")
        labels = domain.split(".")
        if len(domain) > 253 or any(
            not re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label)
            for label in labels
        ):
            sys.exit(f"PSL rule is invalid at line {number}")
        rules.add(prefix + domain)
        section_rules[section] += 1
    if not all(section_rules.values()):
        sys.exit("PSL download contains an empty section")
    header = [
        "# Public Suffix List for Squidreports domain grouping.",
        "# Source: https://publicsuffix.org/list/public_suffix_list.dat",
        "# VERSION: " + version.group(1),
        "# COMMIT: " + commit.group(1),
        "# This Source Code Form is subject to the terms of the Mozilla Public",
        "# License, v. 2.0. If a copy of the MPL was not distributed with this",
        "# file, You can obtain one at https://mozilla.org/MPL/2.0/.",
        "# ICANN and PRIVATE rules; IDNs stored as ASCII/Punycode.",
        "# Wildcard (*) and exception (!) rules are preserved.",
    ]
    Path(sys.argv[2]).write_text("\n".join(header + sorted(rules)) + "\n", encoding="ascii")
    print(len(rules))
except (OSError, UnicodeError) as error:
    sys.exit(f"PSL input/output error: {type(error).__name__}")
