"""Integration check. Pass a packaged PS3toApple.app; all saves stay in a temp home."""
import json
import os
import shutil
import struct
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

SRC = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(SRC))
from preflight import check_space

def verify(app):
    resources = app.resolve()/'Contents/Resources'
    cli = resources/'build.sh'
    with tempfile.TemporaryDirectory() as temp:
        base=Path(temp)
        def inspect(path, ok):
            r=subprocess.run([cli,'--inspect',path],text=True,capture_output=True,timeout=10)
            assert (r.returncode==0)==ok,(r.stdout,r.stderr)
            return json.loads(r.stdout) if ok else r.stderr
        source=resources/'Signal'
        info=inspect(source,True)
        assert info['title']=='Сигнал' and info['version']=='01.00' and info['serial']=='SIGN00001'
        assert info['modules'] == {'prx': [], 'spu': []}
        assert inspect(resources/'Sample.elf',True)['modules'] is None
        disc = base/'disc'
        shutil.copytree(source, disc)
        usr = disc/'PS3_GAME/USRDIR'
        (usr/'A.SPRX').write_bytes(b'prx')
        header = bytearray(64)
        header[:6] = b'\x7fELF\x01\x02'
        struct.pack_into('>HH', header, 16, 2, 23)
        (usr/'sound.job').write_bytes(header)
        container = bytearray(112)
        container[:4] = b'SCE\0'
        struct.pack_into('>Q', container, 48, len(container))
        (usr/'effects.self').write_bytes(container + header)
        struct.pack_into('>HH', header, 16, 0xffa4, 21)
        (usr/'library.bin').write_bytes(header)
        (usr/'ordinary.spu').write_bytes(b'unrelated data')
        modules = {'prx': ['USRDIR/A.SPRX', 'USRDIR/library.bin'], 'spu': ['USRDIR/effects.self', 'USRDIR/sound.job']}
        assert inspect(disc,True)['modules'] == modules
        (usr/'EBOOT.ELF').write_bytes(b'SCE\0' + bytes(108))
        detail = json.loads(subprocess.check_output([cli,'--inspect-details',disc],text=True))
        assert 'зашифрован' in detail['issue'] and detail['modules'] == modules and detail['serial'] == 'SIGN00001'
        assert 'зашифрован' in inspect(disc,False)
        assert 'USRDIR' in inspect(base,False)
        wrong=base/'bad.bin'
        for data, reason in [(b'SCE\0'+bytes(62),'зашифрован'),(b'no','распаковать'),(b'\x7fELF'+bytes(60),'PowerPC')]:
            wrong.write_bytes(data); assert reason in inspect(wrong,False)
        with patch('preflight.shutil.disk_usage') as usage:
            usage.return_value.free=0
            try: check_space(base,128)
            except ValueError as e: assert 'Недостаточно места' in str(e)
            else: raise AssertionError('space check failed')
        game=base/'Тест сохранений.app'
        build = subprocess.run([cli,source,game],check=True,capture_output=True,text=True,timeout=60)
        meta = json.loads((game/'Contents/Resources/Build.json').read_text())
        assert meta['buildStages'][0] == "Проверка файлов игры"
        assert "Компоновка приложения" in meta['buildStages']
        count = meta['compiledFiles']
        assert count > 0
        progress = [line for line in build.stdout.splitlines() if line.startswith('◇ ')]
        assert progress == [f'◇ {i}/{count}' for i in range(count+1)]
        assert build.stdout.index(progress[-1]) < build.stdout.index("◆ Компоновка приложения")
        env={**os.environ,'CFFIXED_USER_HOME':temp}
        for buttons,scene,level in [(b'21q','УЗЕЛ 2',1),(b'q','УЗЕЛ 2',1),(b'212q','СВЯЗЬ УСТАНОВЛЕНА',4)]:
            run=subprocess.run([game/'Contents/MacOS/Launch','--console'],input=buttons,env=env,capture_output=True,timeout=15)
            assert run.returncode==0,run.stderr
            latest=next(base.rglob('LatestRun.json'))
            current=latest.parent/'Runs'/json.loads(latest.read_text())
            record=json.loads((current/'run.json').read_text())
            assert record['exitCode']==0 and 'ended' in record
            assert scene in (current/'screen.txt').read_text()
            assert not (current/'first-frame').exists()
            assert (latest.parent/'dev_hdd0/home/00000001/savedata/SIGNAL01.dat').read_bytes()==bytes([level])
        # Preserve bundle identity and simulate a guest engine that exits early.
        replacement=base/'false'
        replacement.write_text('#!/bin/sh\nexit 7\n')
        replacement.chmod(0o755)
        replacement.replace(game/'Contents/MacOS/Game')
        failure=subprocess.run([game/'Contents/MacOS/Launch','--console'],env=env,capture_output=True,timeout=10)
        assert failure.returncode!=0
        record=json.loads((latest.parent/'Runs'/json.loads(latest.read_text())/'run.json').read_text())
        assert record['exitCode']==failure.returncode and not record['signal'],(record,failure.returncode, failure.stderr)
    print('PASS: metadata, invalid files, space check, export, progress, resume, game completion and failed run report.')

if __name__=='__main__':
    verify(Path(sys.argv[1]))
