import shutil, json, pathlib, re, subprocess, sys
root=pathlib.Path(sys.argv[1]); out=root/'music'; out.mkdir(exist_ok=True)
for i in (0,1,2,3,5):
    file=root/f'library/{i}.flac'; data=file.read_bytes(); tags={}
    assert data[:4]==b'fLaC'
    off=4; picture=None
    while off<len(data):
        kind=data[off]; n=int.from_bytes(data[off+1:off+4],'big'); off+=4
        if kind&127==0:
            audio=int.from_bytes(data[off+10:off+18], 'big');rate=audio>>44; duration=round((audio & ((1<<36)-1))*1000/rate)
        if kind&127==6:
            q=off+4
            for _ in range(2): q+=4+int.from_bytes(data[q:q+4],'big')
            q+=20; picture=data[q:off+n]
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
    track=dict(id=i+10,title=tags['title'],artist=tags['artist'],album=tags.get('album'),durationMS=duration)
    lines=sorted(lines.values(),key=lambda l:l['time'])
    for a,b in zip(lines,lines[1:]): a['duration']=b['time']-a['time']
    (out/f'{i+10}.json').write_text(json.dumps(dict(track=track,lyrics=lines,audioExtension='flac',quality='hiResolution' if rate>44100 else 'lossless')))
    shutil.copyfile(file,out/f'{i+10}.flac')
    if picture:
        temp=root/'source-image';temp.write_bytes(picture)
        subprocess.run(['sips','-Z','400','-s','format','jpeg',str(temp),'--out',str(out/f'{i+10}.flac.jpg')],check=True)
tracks=[json.loads((out/f'{i}.json').read_text())['track'] for i in (10,11,12,13,15)]
(out/'catalog.json').write_text(json.dumps(dict(tracks=tracks,playlists=[dict(id=0,name='Favorites',tracks=[]),dict(id=24,name='Test',tracks=[11,15])],updatedAt=0)))
