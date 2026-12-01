"""Integration check. Pass a packaged PS3toApple.app; all saves stay in a temp home."""
import json
import os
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
        assert inspect(resources/'Sample.elf',True)['version'] is None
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
        subprocess.run([cli,source,game],check=True,capture_output=True,timeout=60)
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
