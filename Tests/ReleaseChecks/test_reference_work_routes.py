import pathlib,re,sys
s=pathlib.Path(sys.argv[1]).read_text()
rows={m[0]:(m[1],m[2]) for m in re.findall(r'\.init\(id: "([^"]+)", title: "([^"]+)".*?route: (\.[a-zA-Z]+)',s)}
for key,value in {'files':('Files','.desk'),'scheduled':('Tasks','.dailyReview'),'plugins':('Plugins','.skills'),'projects':('Projects','.projects')}.items():
    assert rows.get(key)==value,(key,rows.get(key))
for key,term in {'space':'library','scheduled':'automations','plugins':'integrations','files':'attachments'}.items():
    assert re.search(rf'"{key}": \[[^\]]*"{term}"',s), (key,term)
assert 'terms.allSatisfy' in s
assert 'case .desk' not in s or 'Route' in s
print('PASS: desktop Workspace search and safe route source contract')
