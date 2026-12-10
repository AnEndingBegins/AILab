import json, re, sqlite3
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
ZHEJIANG = ROOT / 'ml/source_data/zhejiang_a3_plus_snapshot_2026-12-10.json'
ANHUI = ROOT / 'ml/source_data/anhui_5a_snapshot_2026-12-10.json'
zhejiang_doc = json.loads(ZHEJIANG.read_text(encoding='utf-8'))
anhui_doc = json.loads(ANHUI.read_text(encoding='utf-8'))
meta, source_rows = zhejiang_doc['metadata'], zhejiang_doc['records']
county = {
    '330302': '鹿城区', '330303': '龙湾区', '330304': '瓯海区', '330305': '洞头区',
    '330324': '永嘉县', '330326': '平阳县', '330327': '苍南县', '330328': '文成县',
    '330329': '泰顺县', '330381': '瑞安市', '330382': '乐清市',
}
def tags_for(row):
    if row.get('category'):
        return [tag.strip() for tag in row['category'].split(',') if tag.strip()]
    text = f"{row.get('official_type', '')} {row['name']} {row.get('description', '')}"
    tags = []
    if re.search(r'亲子|儿童|少儿|家庭|动物园|水上乐园|主题公园|乐园|游乐|研学', text): tags.append('亲子')
    if re.search(r'山脉|山岳|山水|森林|溪流|河流|湖|海|瀑布|湿地|洞窟|自然|生态|温泉|漂流|峡谷|岛|沙滩|田园', text): tags.append('自然')
    if re.search(r'古迹|故居|古镇|古村|古街|古建筑|历史|文化|遗址|纪念馆|博物馆|宗教|寺|祠|书院|名人|非遗', text): tags.append('历史')
    return tags or ['其他']

normalized = []
for row in source_rows:
    if not row['name']:
        continue
    try:
        lat, lon = map(float, row['coordinate'].split(',')[:2])
    except (ValueError, AttributeError):
        continue
    normalized.append({
        'source_id': row['id'], 'province': '浙江省', 'city': '温州市',
        'district': county.get(row['admin_code'], '温州市'), 'name': row['name'],
        'level': row['level'], 'category': ','.join(tags_for(row)),
        'official_type': row['official_type'], 'description': row['description'],
        'address': row['address'], 'latitude': lat, 'longitude': lon,
        'source_name': meta['dataset_name'], 'source_agency': meta['source_agency'],
        'source_url': meta['source_url'], 'source_updated_at': meta['dataset_updated_at'],
        'downloaded_at': meta['downloaded_at'],
    })

# MCT lists official 5A names and locations but does not publish coordinates.
# Keep coordinates NULL rather than inventing them.
for row in anhui_doc['records']:
    item = dict(row)
    item['category'] = ','.join(tags_for(item))
    normalized.append(item)

sources = [
    {
        'dataset_name': meta['dataset_name'], 'source_agency': meta['source_agency'],
        'platform': meta['platform'], 'source_url': meta['source_url'],
        'license_url': meta['license_url'], 'license_note': meta['license'],
        'dataset_updated_at': meta['dataset_updated_at'], 'downloaded_at': meta['downloaded_at'],
        'source_total_records': meta['source_total_records'],
        'active_records_imported': len([x for x in normalized if x['province'] == '浙江省']),
        'geographic_scope': '浙江省标题的数据集实际可用记录仅覆盖温州市。',
    },
    anhui_doc['metadata'],
]
combined_meta = {
    'sources': sources,
    'geographic_scope': '浙江省温州市56条在册3A及以上景区；安徽省13个国家5A景区。安徽记录来自文化和旅游部名录，未提供经纬度；两地数据均不代表当地所有景点。',
    'downloaded_at': '2026-12-10',
    'category_note': '亲子/自然/历史标签由应用根据官方名称和类型规则整理，并非来源单位官方分类。',
}
(ROOT / 'assets/data/attractions.json').write_text(json.dumps(normalized, ensure_ascii=False, indent=2), encoding='utf-8')
(ROOT / 'assets/data/source_metadata.json').write_text(json.dumps(combined_meta, ensure_ascii=False, indent=2), encoding='utf-8')
regions = sorted({'浙江省', '温州市', '安徽省', *[x['city'] for x in normalized], *[x['district'] for x in normalized if x['district']]}, key=len, reverse=True)
(ROOT / 'assets/data/regions.json').write_text(json.dumps(regions, ensure_ascii=False, indent=2), encoding='utf-8')
db_path = ROOT / 'assets/data/attractions.sqlite'
if db_path.exists(): db_path.unlink()
con = sqlite3.connect(db_path)
con.execute('''CREATE TABLE attractions(
 id INTEGER PRIMARY KEY, source_id TEXT, province TEXT NOT NULL, city TEXT NOT NULL, district TEXT NOT NULL,
 name TEXT NOT NULL UNIQUE, level TEXT, category TEXT, official_type TEXT, description TEXT, address TEXT,
 latitude REAL, longitude REAL, source_name TEXT, source_agency TEXT, source_url TEXT,
 source_updated_at TEXT, downloaded_at TEXT)''')
con.executemany('''INSERT INTO attractions(source_id,province,city,district,name,level,category,official_type,description,address,latitude,longitude,source_name,source_agency,source_url,source_updated_at,downloaded_at)
VALUES(:source_id,:province,:city,:district,:name,:level,:category,:official_type,:description,:address,:latitude,:longitude,:source_name,:source_agency,:source_url,:source_updated_at,:downloaded_at)''', normalized)
con.execute('CREATE INDEX idx_location ON attractions(province,city,district)')
con.execute('CREATE INDEX idx_level ON attractions(level)')
con.execute('CREATE INDEX idx_source_id ON attractions(source_id)')
con.commit()
print(f"SQLite rows: {len(normalized)}; province/level counts: {con.execute('SELECT province,level,COUNT(*) FROM attractions GROUP BY province,level ORDER BY province,level').fetchall()}")
con.close()
