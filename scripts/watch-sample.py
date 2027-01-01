"""Build an isolated, silent watch library without any user media or network access."""
import json
from pathlib import Path
import sys
import wave
import zlib
from struct import pack


def cover(color):
    def chunk(tag, data):
        return pack('>I', len(data)) + tag + data + pack('>I', zlib.crc32(tag + data))
    header = pack('>IIBBBBB', 64, 64, 8, 2, 0, 0, 0)
    pixels = (b'\0' + bytes(color) * 64) * 64
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header) + chunk(b'IDAT', zlib.compress(pixels)) + chunk(b'IEND', b'')


out = Path(sys.argv[1]) / 'music'
out.mkdir(exist_ok=True)
tracks = []
for index, title, artist in [(10, 'Delta', 'Echo'), (11, 'Alpha', 'Echo'), (12, 'Echo', 'Nova'),
                             (13, 'Bravo', 'Lunar'), (15, 'Charlie', 'Orion')]:
    track = dict(id=index, title=title, artist=artist, album=title, durationMS=120000)
    tracks.append(track)
    lines = [dict(id=str(i), time=i * 10, duration=10, text=f'Line {i}', translation=f'第 {i} 行') for i in range(12)]
    if index == 12:
        text = '这是一行用于测试手表自动换行的文字到此结束'
        lines[0].update(text=text, translation='A translation with a visible ending.',
                        romanization='zhe shi yi hang yong yu ce shi de wen zi',
                        words=[dict(text=text[:4], start=0, end=2), dict(text=text[4:], start=2, end=10)])
        lines[1].update(text='ContinuousEnglishTextWithoutSpaces', translation='英文长词完整显示')
    item = dict(track=track, lyrics=lines, audioExtension='wav', quality='lossless')
    (out / f'{index}.json').write_text(json.dumps(item))
    with wave.open(str(out / f'{index}.wav'), 'wb') as audio:
        audio.setparams((1, 2, 44100, 0, 'NONE', 'not compressed'))
        audio.writeframes(bytes(2 * 44100 * 120))
    (out / f'{index}.wav.jpg').write_bytes(cover((12 * index, 70, 200)))
playlists = [dict(id=0, name='Favorites', tracks=[]), dict(id=24, name='Test', tracks=[11, 15])]
(out / 'catalog.json').write_text(json.dumps(dict(tracks=tracks, playlists=playlists, updatedAt=0)))
