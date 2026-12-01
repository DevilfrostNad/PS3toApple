"""Integration check. Pass a packaged PS3toApple.app; all saves stay in a temp home."""
import hashlib
from contextlib import closing
import json
import os
import select
import shutil
import signal
import struct
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

SRC = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(SRC))
from preflight import check_space

def verify_launcher_exit(game, latest, env):
    previous = latest.read_text()
    with subprocess.Popen([game/'Contents/MacOS/Launch', '--console'], env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL) as launcher, closing(select.kqueue()) as queue:
        child = None
        try:
            limit = time.monotonic() + 8
            while time.monotonic() < limit and launcher.poll() is None:
                current = latest.read_text()
                record = latest.parent/'Runs'/json.loads(current)/'run.json'
                if current != previous and record.exists():
                    child = json.loads(record.read_text()).get('pid')
                    if child:
                        break
                time.sleep(0.025)
            assert child, 'Exported game never started'
            event = select.kevent(child, filter=select.KQ_FILTER_PROC,
                                  flags=select.KQ_EV_ADD, fflags=select.KQ_NOTE_EXIT)
            queue.control([event], 0, 0)
            launcher.kill()
            launcher.wait(timeout=5)
            assert queue.control(None, 1, 5), 'Game survived abrupt launcher exit'
            child = None
        finally:
            if launcher.poll() is None:
                launcher.kill()
            if child:
                try:
                    os.kill(child, signal.SIGKILL)
                except ProcessLookupError:
                    pass

def verify_policy_calls(resources, base):
    tools = resources / 'SDK/tools'
    sys.path.insert(0, str(tools))
    from wrap_spu_elf import wrap
    from spu_elf import fnv1a64
    # brasl $79,0x3fec0; bi $0; nop; bi $0. The interrupt entry at
    # 0xa08 is only reachable by vector. The generated callee has no ELF bytes.
    callee = 0x3fec0
    code = struct.pack('>4I', (0x62 << 23) | ((callee >> 2) << 7) | 79,
                       0x35000000, 0x40200000, 0x35000000)
    elf = base / 'test-policy.elf'
    image = wrap(code, base=0xa00)
    elf.write_bytes(image)
    name = 'spu_' + hashlib.sha256(image).hexdigest()
    lifted = base / 'test-policy'
    command = [sys.executable, '-B', tools / 'build_spu_workloads.py', '--input', elf,
               '--lifted', lifted, '--out', lifted / 'registry.c', '--extra-funcs', name + '=0xa08']
    for target, ok in [(None, False), (0xa08, False), (0x3fe00, False), (callee, True)]:
        args = ['--generated-call', f'{name}={target:#x}'] if target is not None else []
        run = subprocess.run(command + args, capture_output=True, text=True, timeout=15,
                             env=dict(os.environ, PYTHONDONTWRITEBYTECODE='1'))
        assert (run.returncode == 0) == ok, (target, run.stdout, run.stderr)
        assert (lifted / 'registry.c').exists() == ok
    program, = json.loads((lifted / 'inventory.json').read_text())['programs']
    assert program['status'] == 'registered' and program['runtime_generated_calls'] == [callee]
    assert 0xa08 in {start for start, end in program['diagnostics']['functions']}
    assert f'0x{fnv1a64(code):016X}ULL' in (lifted / 'registry.c').read_text()

def verify(app):
    resources = app.resolve()/'Contents/Resources'
    cli = resources/'build.sh'
    with tempfile.TemporaryDirectory() as temp:
        base=Path(temp)
        verify_policy_calls(resources, base)
        queue_check = base / 'lfqueue-check'
        subprocess.run(['xcrun', 'clang', '-Wl,-dead_strip', SRC / 'Tests/LFQueuePush.c',
                        resources / 'SDK/libps3recomp_runtime.a', '-o', queue_check], check=True)
        subprocess.run([queue_check], check=True, timeout=10)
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
        verify_launcher_exit(game, latest, env)
        # Preserve bundle identity and simulate a guest engine that exits early.
        replacement=base/'false'
        replacement.write_text('#!/bin/sh\nexit 7\n')
        replacement.chmod(0o755)
        replacement.replace(game/'Contents/MacOS/Game')
        failure=subprocess.run([game/'Contents/MacOS/Launch','--console'],env=env,capture_output=True,timeout=10)
        assert failure.returncode!=0
        record=json.loads((latest.parent/'Runs'/json.loads(latest.read_text())/'run.json').read_text())
        assert record['exitCode']==failure.returncode and not record['signal'],(record,failure.returncode, failure.stderr)
        # Inspect the environment delivered by the real standalone launcher.
        child = game/'Contents/MacOS/Game'
        child.write_text('#!/bin/sh\nprintenv PS3RECOMP_MSL_CACHE\n')
        metadata = game/'Contents/Resources/Build.json'
        metadata.write_text(json.dumps({**meta, 'textConsole': False}))
        env.pop('PS3RECOMP_MSL_CACHE', None)
        launch = [game/'Contents/MacOS/Launch', '--console']
        default = Path(subprocess.check_output(launch, env=env, text=True, timeout=10).strip())
        expected = base/'Library/Caches'/latest.parent.name/'MetalShaders'
        assert default.resolve() == expected.resolve() and default.is_dir()
        disabled = subprocess.check_output(launch, env={**env, 'PS3RECOMP_MSL_CACHE': ''}, text=True, timeout=10)
        assert disabled == '\n'
        child.write_text('#!/bin/sh\nprintenv PS3_VERBOSE > "$PS3TOAPPLE_FRAME_FILE"\n')
        for explicit in (None, '1'):
            test_env = dict(env)
            test_env.pop('PS3_VERBOSE', None)
            if explicit is not None:
                test_env['PS3_VERBOSE'] = explicit
            subprocess.run(launch[:1], env=test_env, check=True, timeout=5)
            current = latest.parent/'Runs'/json.loads(latest.read_text())
            assert (current/'first-frame').read_text().strip() == (explicit or '0')
        # A guest can install its own signal handlers. Give it a grace period,
        # then verify that stopping the launcher also reaps an unresponsive guest.
        child.write_text(f'#!{sys.executable}\nimport signal\n'
                         'signal.signal(signal.SIGTERM, signal.SIG_IGN)\n'
                         'signal.alarm(12)\nprint("ready", flush=True)\nsignal.pause()\n')
        with subprocess.Popen(launch, env=env, stdout=subprocess.PIPE, text=True) as stubborn:
            assert select.select([stubborn.stdout], [], [], 5)[0]
            assert stubborn.stdout.readline().strip() == 'ready'
            stubborn.terminate()
            stubborn.wait(timeout=8)
        current = latest.parent/'Runs'/json.loads(latest.read_text())
        record = json.loads((current/'run.json').read_text())
        assert record['signal'] and record['exitCode'] == signal.SIGKILL
    print('PASS: metadata, invalid files, space check, export, progress, resume, game completion and failed run report.')

if __name__=='__main__':
    verify(Path(sys.argv[1]))
