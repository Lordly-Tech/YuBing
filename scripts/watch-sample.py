import json, pathlib, re, subprocess, sys
root=pathlib.Path(sys.argv[1]); out=root/'music'; out.mkdir(exist_ok=True)
for i in (0,2,3,5):
    file=root/f'library/{i}.flac'; data=file.read_bytes(); tags={}
    assert data[:4]==b'fLaC'
    off=4
    while off<len(data):
        kind=data[off]; n=int.from_bytes(data[off+1:off+4],'big'); off+=4
        if kind&127==4:
            p=off
            def integer():
                global p
                p+=4
                return int.from_bytes(data[p-4:p],'little')
            vendor=integer(); p+=vendor
            for _ in range(integer()):
                size=integer(); key,_,value=data[p:p+size].decode('utf-8','replace').partition('=');p+=size
                tags[key.lower()]=value
        off+=n
        if kind&128: break
    lines={}
    for row in tags.get('lyrics','').splitlines():
        m=re.match(r'\[(\d+):(\d+(?:\.\d+)?)\](.*)',row)
        if m and m[3].strip():
            t=60*int(m[1])+float(m[2]); text=m[3].strip()
            if t in lines:lines[t]['translation']=text
            else:lines[t]=dict(id=str(t),time=t,text=text)
    track=dict(id=i+10,title=tags['title'],artist=tags['artist'])
    (out/f'{i+10}.json').write_text(json.dumps(dict(track=track,lyrics=list(lines.values()))))
    subprocess.run(['afconvert','-f','m4af','-d',*(['alac'] if i in (5,3) else ['aac','-b','256000']),str(file),str(out/f'{i+10}.m4a')],check=True)

