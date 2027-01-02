"""Edit the generated C of the JIT: link a send only when its call site has missed before.

A call site that has not been seen lately is remembered and left unlinked, so code that runs once does not pay for
rewriting and flushing its sends.  The table only holds hints: a wrong one links a send early or late."""
import re, sys
path = sys.argv[1]
text = open(path).read()
head = re.compile(r"\nlinkSendAtintooffsetreceiver\(sqInt (\w+),[^()]*\)\n\{(?:\n[^\n;]+;)*\n")
trial = """
	{
		static usqInt missed[4096];
		static int first = -1;
		usqInt *last = &missed[(((usqInt) SITE) >> 2) & 4095];
		if (first < 0) first = getenv("LP_LINK_FIRST") != NULL;
		if (!first && *last != (usqInt) SITE) {
			*last = (usqInt) SITE;
			return;
		}
	}
"""
text, found = head.subn(lambda m: m.group(0) + trial.replace("SITE", m.group(1)), text)
text = "#include <stdlib.h>\n" + text
if found != 1:
    sys.exit(f"{path}: linkSendAt found {found} times")
open(path, "w").write(text)
