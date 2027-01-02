#!/usr/bin/env python3
"""Patch the generated Cogit so that the machine-code methods start LP_ZONE_SHIFT bytes later (a multiple of 8).

    zoneshift.py <cogitX64SysV.c or cogitaarch64.c> <out.c>

The trampolines stay where they are; only the start of the method zone moves. This is a measuring aid: it
shows how much the speed of the JIT's code depends on where that code sits relative to 64-byte lines.
"""
import re
import sys


text = open(sys.argv[1]).read()
calls = list(re.finditer(r"\tmanageFromto\((\w+\(methodZoneBase\)|methodZoneBase), _endAddress\);\n", text))
second = calls[1]   # the one after the trampolines are generated
patch = '\t{ char *_shift = getenv("LP_ZONE_SHIFT"); if (_shift) %s += atoi(_shift) & ~7; }\n' % second.group(1)   # the zone is already filled with stops
open(sys.argv[2], "w").write(text[:second.start()] + patch + text[second.start():])
