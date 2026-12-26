"""Shows build and test results as annotations, so they can be read without opening the logs."""
import base64
import pathlib
import re

KEEP = re.compile(r"error:|FAIL|^ok |Ran \d|Executed \d|SELF-TEST|^Built|building package|Error|fatal|[Cc]rash|page error|CONSOLE|graphics:|skip ")
for file in sorted(pathlib.Path("log").glob("*.txt")):
    content = file.read_text(errors="replace")
    lines = [line for line in content.splitlines() if KEEP.search(line) and not re.match(r"\s*\d*\s*\|", line)]
    text = "\n".join(dict.fromkeys(lines)) or content[-1500:]
    print(f"::notice title={file.name}::" + text[-9000:].replace("%", "%25").replace("\n", "%0A"))

for file in sorted(pathlib.Path("thumbnails").glob("*.jpg")):
    print(f"::notice title={file.name}::" + base64.b64encode(file.read_bytes()).decode()[:60000])
