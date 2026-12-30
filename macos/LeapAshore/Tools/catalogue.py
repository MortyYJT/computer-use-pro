"""Build a local search index only from the sibling project's public school snapshots."""
from pathlib import Path
from collections import Counter
import hashlib
import json
import sys
from urllib.parse import urlsplit

root = Path(sys.argv[1])
schools = json.loads((root / 'web/prototype-fixtures/overseas-institutions.json').read_text())
names = {s['name_en']: s for s in schools['institutions']}
result = {}
for file in sorted((root / 'api/data/requirements').glob('*.json')):
    data = json.loads(file.read_text())
    if not isinstance(data, dict) or not data.get('school_name_en'):
        continue
    school = data['school_name_en']
    info = names.get(school, {})
    for p in data.get('programs') or []:
        url = p.get('url') or ''
        parts = urlsplit(url)
        if parts.scheme != 'https' or not parts.hostname or parts.username or not p.get('name'):
            continue
        key = hashlib.sha256((school + '\n' + p['name'] + '\n' + url).encode()).hexdigest()[:20]
        fields = p.get("fields") or {}
        def excerpt(field):
            value = fields.get(field) or {}
            if not isinstance(value, dict):
                return None
            return value.get('quote') if isinstance(value.get('quote'), str) else None
        result[key] = dict(slug=key, university=info.get('name_zh') or school, original=school,
            country=info.get('region_zh') or data.get('country'), name=p['name'], source=dict(url=url),
            collected=data.get('collected_at'), academicRequirement=excerpt('academic'),
            englishRequirement=excerpt('ielts'))
if not result:
    raise SystemExit("Missing LeapAshore catalogue snapshots")
counts = Counter((p["university"], p["name"]) for p in result.values())
for p in result.values():
    if counts[p["university"], p["name"]] > 1:
        # Some schools publish multiple pathways under the same course title.
        # Keep the source visible rather than merging on its title.
        p["variant"] = p["source"]["url"].removeprefix("https://")
Path(sys.argv[2]).write_text(json.dumps(list(result.values()), ensure_ascii=False, separators=(',', ':')))
print('Indexed',len(result),'programs from',len({r['original'] for r in result.values()}),'institutions')
