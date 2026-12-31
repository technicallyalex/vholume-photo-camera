"""Fixture tests; these do not claim a live Linux/Proton gameplay session."""

import contextlib
import ctypes
import ctypes.util
import hashlib
import importlib.util
import io
import json
import os
import re
import shutil
import sys
import tempfile
import subprocess
import threading
import time
import types
import unittest
import zipfile
from pathlib import Path
from pathlib import PurePosixPath
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
MOD = ROOT / 'ue4ss/Mods/VHOLUMEPhotoCamera'
OVERLAY = ROOT / 'platforms/linux'
PACKAGE = ROOT / '.work/linux-package'
WORK = ROOT / '.work'
WORK.mkdir(exist_ok=True)


def module(name, file):
    spec = importlib.util.spec_from_file_location(name, file)
    value = importlib.util.module_from_spec(spec)
    exec(compile(file.read_bytes(), str(file), 'exec'), value.__dict__)
    return value


installer = module('linux_installer', PACKAGE / 'install-linux.py')
bridge = module('linux_bridge', OVERLAY / 'Proton/bridge.py')


def hashes(root):
    return {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in root.rglob('*') if p.is_file()}


class Fixtures(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='linux-test-', dir=WORK)
        self.root = Path(self.temp.name)
        assert self.root.parent.resolve() == WORK.resolve()
        self.addCleanup(self.temp.cleanup)
        self.prefix = self.root / 'pfx'
        (self.prefix / 'drive_c').mkdir(parents=True)

    def game(self, name='Game With Spaces'):
        path = self.root / name / 'VHOLUME/Binaries/Win64'
        path.mkdir(parents=True)
        (path / 'VHOLUME-Win64-Shipping.exe').write_bytes(b'not an executable; test fixture')
        paks = path.parents[1] / 'Content/Paks'
        paks.mkdir(parents=True)
        footer = bytearray(221)
        footer[41:61] = bytes.fromhex(installer.GAME_INDEX)
        (paks / 'VHOLUME-Windows.pak').write_bytes(footer)
        return path

    def service(self):
        ipc = self.root / 'ipc'
        ipc.mkdir()
        return bridge.FolderService(ipc, {'prefix': str(self.prefix)}, {})


class InstallerTests(Fixtures):
    def test_shared_runtime_matches_current_windows_candidate(self):
        prefix='ue4ss/Mods/VHOLUMEPhotoCamera/'
        expected={prefix+'Scripts/'+name:(MOD/'Scripts'/name).read_bytes()
                  for name in ('main.lua','studio_ui.lua','capture_settings.lua')}
        main=expected[prefix+'Scripts/main.lua'].decode()
        main=re.sub(r'local cameraVersion = "[^"]+"','local cameraVersion = "'+installer.VERSION+'"',main)
        expected[prefix+'Scripts/main.lua']=main.encode()
        with zipfile.ZipFile(PACKAGE / installer.MOD_ARCHIVE) as archive:
            for path in MOD.rglob('*'):
                if not path.is_file() or '__pycache__' in path.parts:continue
                relative=path.relative_to(MOD).as_posix()
                if relative in ('Scripts/photo_folder.lua','Scripts/platform.lua','Scripts/Photo-Folder.ps1','Scripts/PhotoFolder.dll','Tools/PhotoCameraDng.exe'):continue
                self.assertEqual(expected.get(prefix+relative,path.read_bytes()),archive.read(prefix+relative),relative)
            self.assertNotIn(prefix+'Scripts/capture_settings_shared.lua',archive.namelist())
            names=archive.namelist()
            self.assertFalse(any(n.endswith(('.exe','.ps1')) for n in names))
            binary=archive.read('ue4ss/Mods/VHOLUMEPhotoCamera/Proton/Native/PhotoCameraDng')
            self.assertEqual(binary[:4],b'\x7fELF')

    @unittest.skipUnless(sys.platform == 'linux', 'Uses real Linux /proc and advisory locks')
    def test_linux_cli_install_and_lock(self):
        bin_path = self.game()
        command = [sys.executable, str(PACKAGE / 'install-linux.py'), '--game-path', str(bin_path)]
        result = subprocess.run(command, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        import fcntl
        with (bin_path / '.PhotoCamera-installer.lock').open('w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = subprocess.run(command, capture_output=True, text=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(list(bin_path.glob('.PhotoCamera-install-*')))

    def test_proc_game_detection(self):
        proc = self.root / 'proc'
        (proc / '123').mkdir(parents=True)
        (proc / '123/cmdline').write_bytes(b'wine64\0Z:\\games\\VHOLUME-Win64-Shipping.exe\0')
        self.assertTrue(installer.game_running(proc))
        (proc / '123/cmdline').write_bytes(b'python3\0install-linux.py\0')
        self.assertFalse(installer.game_running(proc))

    @unittest.skipUnless(sys.platform == 'linux', 'Tests actual POSIX directory symlinks')
    def test_symlink_mod_directory_rejected(self):
        bin_path = self.game()
        (bin_path / 'ue4ss/Mods').mkdir(parents=True)
        outside = self.root / 'outside'
        outside.mkdir()
        (bin_path / 'ue4ss/Mods/VHOLUMEPhotoCamera').symlink_to(outside, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symlinked'):
            installer.install(PACKAGE, bin_path, running_check=lambda: False)
        self.assertFalse(list(outside.iterdir()))

    def test_fresh_and_upgrade_preserve_every_old_file(self):
        bin_path = self.game()
        with contextlib.redirect_stdout(io.StringIO()):
            installer.install(PACKAGE, bin_path, self.prefix, running_check=lambda: False)
        target = bin_path / 'ue4ss/Mods/VHOLUMEPhotoCamera'
        self.assertTrue((target / 'Proton/install.json').is_file())
        self.assertTrue((target / 'Proton/Native/PhotoCameraDng').is_file())
        if sys.platform=='linux':self.assertTrue(os.access(target / 'Proton/Native/PhotoCameraDng',os.X_OK))
        self.assertFalse((target / 'Scripts/Photo-Folder.ps1').exists())
        self.assertFalse((target / 'Scripts/PhotoFolder.dll').exists())
        self.assertEqual(installer.digest(bin_path / 'ue4ss/UE4SS.dll'), installer.LOADER_DLL_SHA256)
        (target / 'user-owned.txt').write_text('keep previous mod intact')
        settings = bin_path / 'ue4ss/VHOLUMEPhotoCamera.keys.input-preview'
        settings.write_text('custom user settings')
        original = hashes(target)
        loader_before = (bin_path / 'ue4ss/UE4SS-settings.ini').read_bytes()
        with contextlib.redirect_stdout(io.StringIO()):
            backup = installer.install(PACKAGE, bin_path, self.prefix, running_check=lambda: False)
        self.assertEqual(hashes(backup / installer.MOD_NAME), original)

        self.assertEqual(settings.read_text(), 'custom user settings')
        self.assertEqual((bin_path / 'ue4ss/UE4SS-settings.ini').read_bytes(), loader_before)
        self.assertNotIn('user-owned.txt', hashes(target))
        self.assertFalse(list(bin_path.glob('.PhotoCamera-install-*')))
        option = (bin_path / 'ue4ss/PhotoCamera-Linux-Launch-Options.txt').read_text()
        self.assertTrue(option.startswith('python3 '))
        self.assertTrue(option.endswith(' %command%\n'))

    def test_camera_only_payload_and_arm(self):
        bin_path = self.game()
        with contextlib.redirect_stdout(io.StringIO()):
            installer.install(PACKAGE, bin_path, self.prefix)
        self.assertFalse((bin_path / 'ue4ss/Mods' / installer.VIEWMODEL).exists())
        self.assertFalse((bin_path.parents[1] / 'Content/Paks' / installer.PATCH).exists())
        with zipfile.ZipFile(PACKAGE / installer.MOD_ARCHIVE) as archive:
            self.assertTrue(all(n.startswith('ue4ss/Mods/VHOLUMEPhotoCamera/') for n in archive.namelist()))
            for name in ('Scripts/operator_arm.lua', 'Assets/Camera/arm-data.lua', 'Assets/Camera/arm-albedo.png'):
                self.assertEqual((bin_path / 'ue4ss/Mods/VHOLUMEPhotoCamera' / name).read_bytes(),
                                 archive.read('ue4ss/Mods/VHOLUMEPhotoCamera/' + name))
        self.assertEqual((bin_path / 'ue4ss' / installer.LAUNCH_FILE).read_text().strip(), installer.launch_option(bin_path))

    def test_preserve_independent_mod(self):
        bin_path = self.game()
        selector = bin_path / 'ue4ss/Mods/VHOLUMEViewmodel/Scripts/main.lua'
        selector.parent.mkdir(parents=True)
        selector.write_text('custom')
        patch_file = bin_path.parents[1] / 'Content/Paks' / installer.PATCH
        patch_file.write_bytes(b'custom patch')
        with contextlib.redirect_stdout(io.StringIO()):
            installer.install(PACKAGE, bin_path, self.prefix)
        self.assertEqual(selector.read_text(), 'custom')
        self.assertEqual(patch_file.read_bytes(), b'custom patch')

    def test_upgrade_keeps_custom_prefix_in_steam_library(self):
        bin_path = self.game('steamapps/common/VHOLUME')
        with contextlib.redirect_stdout(io.StringIO()):
            installer.install(PACKAGE, bin_path, self.prefix)
            installer.install(PACKAGE, bin_path)
        config = bin_path / 'ue4ss/Mods/VHOLUMEPhotoCamera/Proton/install.json'
        self.assertEqual(json.loads(config.read_text())['prefix'], str(self.prefix))

    def test_rollback_after_camera_is_replaced(self):
        for name in (installer.MOD_NAME, installer.LAUNCH_FILE):
            with self.subTest(failed=name), contextlib.redirect_stdout(io.StringIO()):
                bin_path = self.game(name)
                installer.install(PACKAGE, bin_path, self.prefix)
                (bin_path / 'ue4ss/Mods/VHOLUMEPhotoCamera/prefs.txt').write_text('saved')
                before = hashes(bin_path.parents[1])
                rename = Path.rename
                def fail_stage(path, dest):
                    if path.name == name and path.parent.name.startswith('.PhotoCamera-install-'):
                        raise OSError('simulated failure')
                    return rename(path, dest)
                with patch.object(Path, 'rename', fail_stage), self.assertRaisesRegex(OSError, 'simulated'):
                    installer.install(PACKAGE, bin_path, self.prefix)
                self.assertEqual(hashes(bin_path.parents[1]), before)

    def test_wrong_build_and_disabled_mod_are_rejected(self):
        bin_path = self.game()
        stock = bin_path.parents[1] / 'Content/Paks/VHOLUME-Windows.pak'
        data = stock.read_bytes()
        stock.write_bytes(bytes(221))
        with self.assertRaisesRegex(ValueError, '27627128'):
            installer.install(PACKAGE, bin_path)
        stock.write_bytes(data)
        mods = bin_path / 'ue4ss/Mods'
        mods.mkdir(parents=True)
        (mods / 'mods.txt').write_text('VHOLUMEPhotoCamera : 0\n')
        before = hashes(bin_path.parents[1])
        with self.assertRaisesRegex(ValueError, 'disabled'):
            installer.install(PACKAGE, bin_path)
        self.assertEqual(hashes(bin_path.parents[1]), before)

    def test_dry_run_writes_nothing(self):
        bin_path = self.game()
        before = hashes(bin_path.parents[1])
        with contextlib.redirect_stdout(io.StringIO()):
            installer.install(PACKAGE, bin_path, self.prefix, True, lambda: False)
        self.assertEqual(before, hashes(bin_path.parents[1]))

    def test_reject_running_game(self):
        bin_path = self.game()
        with self.assertRaisesRegex(RuntimeError, 'Close VHOLUME'):
            installer.install(PACKAGE, bin_path, running_check=lambda: True)
        self.assertFalse((bin_path / 'ue4ss').exists())

    def test_race_start_aborts_before_modifications(self):
        bin_path = self.game()
        calls = iter((False, True))
        with self.assertRaisesRegex(RuntimeError, 'started during'):
            installer.install(PACKAGE, bin_path, running_check=lambda: next(calls))
        self.assertFalse((bin_path / 'ue4ss').exists())
        self.assertFalse(list(bin_path.glob('.PhotoCamera-install-*')))

    def test_reject_partial_loader(self):
        bin_path = self.game()
        (bin_path / 'dwmapi.dll').write_bytes(b'custom loader')
        with self.assertRaisesRegex(ValueError, 'Partial or custom'):
            installer.install(PACKAGE, bin_path, running_check=lambda: False)
        self.assertEqual((bin_path / 'dwmapi.dll').read_bytes(), b'custom loader')

    def test_corrupt_package_rejected(self):
        bin_path = self.game()
        with patch.object(installer, 'MOD_SHA256', '0' * 64):
            with self.assertRaisesRegex(ValueError, 'damaged archive'):
                installer.install(PACKAGE, bin_path, running_check=lambda: False)
        self.assertFalse((bin_path / 'ue4ss').exists())

    def test_restore_old_mod_if_commit_fails(self):
        bin_path = self.game()
        with contextlib.redirect_stdout(io.StringIO()):
            installer.install(PACKAGE, bin_path, self.prefix, running_check=lambda: False)
        old = bin_path / 'ue4ss/Mods/VHOLUMEPhotoCamera'
        before = hashes(old)
        rename = Path.rename
        def fail_commit(path, destination):
            if path.parent.name.startswith('.PhotoCamera-install-'):
                raise OSError('simulated final move failure')
            return rename(path, destination)
        with patch.object(Path, 'rename', fail_commit):
            with self.assertRaisesRegex(OSError, 'simulated'):
                installer.install(PACKAGE, bin_path, self.prefix, running_check=lambda: False)
        self.assertEqual(before, hashes(old))
        self.assertFalse(list(bin_path.glob('.PhotoCamera-install-*')))

    def test_steam_library_with_spaces(self):
        steam = self.root / 'home/.local/share/Steam'
        (steam / 'steamapps').mkdir(parents=True)
        library = self.root / 'Extra Library'
        game = library / 'steamapps/common/VHOLUME/VHOLUME/Binaries/Win64'
        game.mkdir(parents=True)
        (game / 'VHOLUME-Win64-Shipping.exe').write_bytes(b'fixture')
        (library / 'steamapps/appmanifest_4131730.acf').write_text('"installdir" "VHOLUME"')
        encoded = str(library).replace('\\', '\\\\')
        (steam / 'steamapps/libraryfolders.vdf').write_text('"path" "' + encoded + '"')
        self.assertEqual(installer.steam_games(self.root / 'home'), [game.resolve()])

    def test_reject_archive_traversal(self):
        bad = self.root / 'bad.zip'
        with zipfile.ZipFile(bad, 'w') as z:
            z.writestr('ue4ss/Mods/VHOLUMEPhotoCamera/../../../outside.txt', b'bad')
        with zipfile.ZipFile(bad) as z, self.assertRaisesRegex(ValueError, 'Unsafe path'):
            installer.extract_mod(z, self.root / 'target')
        self.assertFalse((self.root / 'outside.txt').exists())


class BridgeTests(Fixtures):
    @unittest.skipUnless(sys.platform == 'linux', 'Tests actual Proton-style POSIX drive mappings')
    def test_real_proton_symlinks(self):
        devices = self.prefix / 'dosdevices'
        devices.mkdir()
        (devices / 'c:').symlink_to('../drive_c', target_is_directory=True)
        (devices / 'z:').symlink_to('/', target_is_directory=True)
        photos = self.root / 'Photos café'
        self.assertEqual(bridge.unix_path('Z:' + str(photos), self.prefix), photos.resolve())
        self.assertEqual(bridge.windows_path(photos, self.prefix), 'Z:' + str(photos) + '/')
        self.assertEqual(bridge.windows_path(self.prefix / 'drive_c', self.prefix), 'C:/')

    @unittest.skipUnless(sys.platform == 'linux', 'Tests real POSIX session locking')
    def test_duplicate_launcher_rejected(self):
        import fcntl
        base = self.root / 'Proton'
        base.mkdir()
        (base / 'install.json').write_text(json.dumps({'prefix': str(self.prefix)}))
        with (base / '.bridge.lock').open('w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaisesRegex(RuntimeError, 'already running'):
                bridge.launch([sys.executable, '-c', 'pass'], base)

    def test_worker_survives_reply_io_failure(self):
        service = self.service()
        (service.ipc / 'request-100-1.txt').write_text('Prepare\nC:/Bad/')
        (service.ipc / 'request-100-2.txt').write_text('Prepare\nC:/Good/')
        original = service.process
        def process(path):
            if path.name == 'request-100-1.txt':
                raise OSError('simulated reply I/O failure')
            original(path)
        with patch.object(service, 'process', side_effect=process), contextlib.redirect_stderr(io.StringIO()):
            worker = threading.Thread(target=service.worker)
            worker.start()
            try:
                deadline = time.monotonic() + 3
                while not (service.ipc / 'reply-100-2.txt').exists() and time.monotonic() < deadline:
                    time.sleep(.02)
                self.assertTrue((service.ipc / 'reply-100-2.txt').exists())
                self.assertTrue(worker.is_alive())
            finally:
                service.close()
                worker.join(timeout=3)
        self.assertFalse(worker.is_alive())

    def test_closing_service_stops_owned_desktop_tool(self):
        service = self.service()
        ready = self.root / 'desktop-ready'
        child = "import pathlib,sys,time;pathlib.Path(sys.argv[1]).write_text('ready');time.sleep(30)"
        worker = threading.Thread(target=service.run_tool, args=([sys.executable, '-c', child, str(ready)],))
        worker.start()
        deadline = time.monotonic() + 3
        while not ready.exists() and time.monotonic() < deadline:
            time.sleep(.02)
        try:
            self.assertTrue(ready.exists())
        finally:
            service.close()
            worker.join(timeout=5)
        self.assertFalse(worker.is_alive())
        self.assertEqual(service.run_tool([sys.executable, '-c', 'pass'])[0], 1)

    def test_unix_z_drive_and_specific_drive_mapping(self):
        class VirtualPath(PurePosixPath):
            def exists(self):
                return str(self) in ('/pfx/dosdevices', '/pfx/drive_c', '/pfx/dosdevices/z:', '/pfx/dosdevices/p:')
            is_dir = exists
            def iterdir(self):
                return iter((VirtualPath('/pfx/dosdevices/z:'), VirtualPath('/pfx/dosdevices/p:')))
            def resolve(self):
                value = str(self)
                for link, target in (('/pfx/dosdevices/z:', ''), ('/pfx/dosdevices/p:', '/home/alex/Pictures')):
                    if value == link or value.startswith(link + '/'):
                        return VirtualPath(target + value[len(link):] or '/')
                return self
        prefix = VirtualPath('/pfx')
        self.assertEqual(bridge.unix_path('Z:/home/alex/Pictures/Camera/', prefix), VirtualPath('/home/alex/Pictures/Camera'))
        with patch.object(bridge, 'Path', VirtualPath):
            self.assertEqual(bridge.windows_path('/home/alex/Pictures/Camera', prefix), 'P:/Camera/')
            self.assertEqual(bridge.windows_path('/other folder/photo', prefix), 'Z:/other folder/photo/')

    def test_dll_override_preserves_other_libraries(self):
        self.assertEqual(bridge.dll_overrides('dxgi=n,b;dwmapi.dll,winmm=b'), 'dxgi=n,b;winmm=b;dwmapi=n,b')
        self.assertEqual(bridge.dll_overrides(''), 'dwmapi=n,b')

    def test_prefix_prefers_steam_environment(self):
        data = self.root / 'custom compatdata'
        (data / 'pfx/drive_c').mkdir(parents=True)
        result = bridge.prefix_path({'prefix': str(self.prefix)}, {'STEAM_COMPAT_DATA_PATH': str(data)})
        self.assertEqual(result, (data / 'pfx').resolve())

    def test_path_round_trip_spaces_unicode(self):
        value = 'C:/Photos/café ; literal $name/'
        path = bridge.unix_path(value, self.prefix)
        self.assertEqual(path, (self.prefix / 'drive_c/Photos/café ; literal $name').resolve())
        self.assertEqual(bridge.windows_path(path, self.prefix), value)

    def test_reject_unmapped_drive_and_bad_path(self):
        for value in ('relative/path', 'Q:/missing', 'C:/bad\npath', '//server/share'):
            with self.assertRaises(ValueError):
                bridge.unix_path(value, self.prefix)

    def test_prepare_creates_only_requested_folder(self):
        service = self.service()
        self.assertEqual(service.handle('Prepare', 'C:/Photos/'), 'OK\nC:/Photos/')
        self.assertTrue((self.prefix / 'drive_c/Photos').is_dir())
        self.assertFalse(list((self.prefix / 'drive_c/Photos').iterdir()))

    def test_choose_and_cancel(self):
        service = self.service()
        chosen = self.prefix / 'drive_c/Photos'
        with patch.object(bridge.shutil, 'which', return_value='/usr/bin/zenity'), patch.object(service, 'run_tool', return_value=(0, str(chosen), '')):
            self.assertEqual(service.handle('Choose', 'C:/'), 'OK\nC:/Photos/')
        with patch.object(bridge.shutil, 'which', return_value='/usr/bin/zenity'), patch.object(service, 'run_tool', return_value=(1, '', '')):
            self.assertEqual(service.handle('Choose', 'C:/'), 'CANCELLED')

    def test_missing_desktop_tools(self):
        service = self.service()
        with patch.object(bridge.shutil, 'which', return_value=None):
            self.assertEqual(service.handle('Choose', 'C:/'), 'NO_DIALOG')
            self.assertEqual(service.handle('Open', 'C:/Photos'), 'NO_OPENER')

    def test_open_uses_argument_list_and_uri(self):
        service = self.service()
        with patch.object(bridge.shutil, 'which', return_value='/usr/bin/xdg-open'), patch.object(service, 'run_tool', return_value=(0, '', '')) as tool:
            self.assertEqual(service.handle('Open', 'C:/Photo Folder/'), 'OK\nC:/Photo Folder/')
            self.assertEqual(tool.call_args.args[0][0], 'xdg-open')
            self.assertIn('Photo%20Folder', tool.call_args.args[0][1])

    def test_dng_only_playback_without_pillow(self):
        import struct
        service = self.service()
        folder = self.prefix / 'drive_c/Photos'
        folder.mkdir()
        dng = folder / 'shot.dng'
        tags = [(254, 1), (256, 8), (257, 8), (259, 1), (262, 2), (273, 120), (279, 192)]
        header = b'II*\0' + struct.pack('<IH', 8, len(tags))
        header += b''.join(struct.pack('<HHII', tag, 4, 1, value) for tag, value in tags)
        dng.write_bytes(header.ljust(120, b'\0') + b'\xff\0\0' * 64)
        (folder / 'shot.exr').touch()
        self.assertEqual(service.handle('List', 'C:/Photos/'), 'OK\nshot.dng')
        with patch.dict(sys.modules, {'PIL': None}):
            preview = service.handle('Preview', 'C:/Photos/shot.dng')
            data = bridge.unix_path(preview[3:], self.prefix).read_bytes()
            self.assertTrue(data.startswith(b'\xff\xd8') and data.endswith(b'\xff\xd9'))
            (folder / 'bad.dng').write_bytes(b'invalid')
            self.assertEqual(service.handle('Preview', 'C:/Photos/bad.dng'), 'ERROR')
        (folder / 'shot.png').write_bytes(b'png')
        self.assertNotIn('shot.dng', service.handle('List', 'C:/Photos/'))

    def test_playback_previews(self):
        service = self.service()
        folder = self.prefix / 'drive_c/Photos'
        folder.mkdir()
        for name in ('first.png', 'first.exr', 'second.jpg', 'third.part.png', 'raw.dng'):
            (folder / name).write_bytes(b'fixture')
        os.utime(folder / 'first.png', (100, 100))
        os.utime(folder / 'second.jpg', (200, 200))
        os.utime(folder / 'raw.dng', (300, 300))
        self.assertEqual(service.handle('List', 'C:/Photos/'), 'OK\nraw.dng\nsecond.jpg\nfirst.png')
        original = 'C:/Photos/first.png'
        with patch.dict(sys.modules, {'PIL': None}):
            self.assertEqual(service.handle('Preview', original), 'OK\n' + original)
        try:
            from PIL import Image
        except ImportError:
            self.skipTest('Pillow required for thumbnail generation')
        Image.new('RGB', (1800, 1200), 'blue').save(folder / 'first.png')
        self.assertEqual(service.handle('Preview', original), 'OK\n' + original)
        service.ipc = self.prefix / 'drive_c/ipc'
        service.ipc.mkdir()
        preview = service.handle('Preview', original)
        self.assertRegex(preview, r'^OK\nC:/ipc/preview-[0-9a-f]{64}\.jpg$')
        with Image.open(bridge.unix_path(preview[3:], self.prefix)) as image:
            self.assertEqual(image.size, (768, 512))
        self.assertEqual(service.handle('Preview', original), preview)

    def test_atomic_request_reply_and_unknown_action(self):
        service = self.service()
        request = service.ipc / 'request-100-1.txt'
        request.write_text('Prepare\nC:/Photos/', encoding='utf-8')
        service.process(request)
        self.assertFalse(request.exists())
        self.assertEqual((service.ipc / 'reply-100-1.txt').read_text(), 'OK\nC:/Photos/')
        with self.assertRaisesRegex(ValueError, 'Unknown'):
            service.handle('Unknown', 'C:/ShouldNotExist/')
        self.assertFalse((self.prefix / 'drive_c/ShouldNotExist').exists())

    def test_launcher_preserves_arguments_and_exit_code(self):
        base = self.root / 'Proton'
        base.mkdir()
        (base / 'install.json').write_text(json.dumps({'prefix': str(self.prefix)}))
        result = self.root / 'child result.json'
        child = "import os,sys,json,pathlib;pathlib.Path(sys.argv[1]).write_text(json.dumps({'override':os.environ['WINEDLLOVERRIDES'],'args':sys.argv[2:]}));sys.exit(7)"
        fake_fcntl = types.SimpleNamespace(LOCK_EX=1, LOCK_NB=2, flock=lambda *args: None)
        locks = patch.dict(sys.modules, {'fcntl': fake_fcntl}) if sys.platform == 'win32' else contextlib.nullcontext()
        with locks:
            for renderer in ('0', ''):
                with self.subTest(wined3d=renderer), patch.dict(os.environ, {'WINEDLLOVERRIDES': 'winmm=n,b', 'PROTON_USE_WINED3D': renderer}):
                    warning = io.StringIO()
                    with contextlib.redirect_stderr(warning):
                        self.assertEqual(bridge.launch([sys.executable, '-c', child, str(result), 'argument with spaces'], base), 7)
                    actual = json.loads(result.read_text())
                    self.assertEqual(actual, {'override': 'winmm=n,b;dwmapi=n,b', 'args': ['argument with spaces']})
                    self.assertNotIn('photo export is disabled', warning.getvalue())
        self.assertFalse((base / 'ipc/ready').exists())

    def test_wined3d_rejected_before_starting_helpers_or_game(self):
        base=self.root/'unsupported Proton'
        with patch.dict(os.environ, {'PROTON_USE_WINED3D':'1'}), patch.object(bridge.subprocess,'Popen')as child:
            with self.assertRaisesRegex(RuntimeError,'Proton.*DXVK'):
                bridge.launch(['proton','run','VHOLUME-Win64-Shipping.exe'],base)
            child.assert_not_called()
        self.assertFalse(base.exists())

    def test_lua_folder_protocol(self):
        lua_name = 'C:/Program Files/Blackmagic Design/DaVinci Resolve/lua5.1.dll' if sys.platform == 'win32' else (os.environ.get('VHOLUME_QA_LUA_LIBRARY') or ctypes.util.find_library('lua5.4'))
        if not lua_name:
            self.fail('Install liblua5.4-0 to run the Lua integration check')
        lua = ctypes.CDLL(str(lua_name))
        lua.luaL_newstate.restype = ctypes.c_void_p
        lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
        lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        if sys.platform == 'win32':
            lua.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
            invoke = lambda: lua.lua_pcall(state, 0, 0, 0)
        else:
            lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_ssize_t, ctypes.c_void_p]
            invoke = lambda: lua.lua_pcallk(state, 0, 0, 0, 0, None)
        lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
        lua.lua_tolstring.restype = ctypes.c_char_p
        lua.lua_close.argtypes = [ctypes.c_void_p]
        state = lua.luaL_newstate()
        lua.luaL_openlibs(state)
        self.addCleanup(lambda: lua.lua_close(state))
        def run(code):
            error = lua.luaL_loadstring(state, code.encode('utf-8')) or invoke()
            if error:
                self.fail(lua.lua_tolstring(state, -1, None).decode())
        for path in [*(MOD / 'Scripts').glob('*.lua'), *(OVERLAY / 'Scripts').glob('*.lua')]:
            run('assert(loadfile(' + json.dumps(path.as_posix()) + '))')
        scripts = self.root / 'Scripts'
        ipc = self.root / 'Proton/ipc'
        saved = self.root / 'Saved'
        for path in (scripts, ipc, saved):
            path.mkdir(parents=True)
        native_root = str(self.root).replace('\\', '/')
        run('local open,rename,remove=io.open,os.rename,os.remove; local function path(p) return (p:gsub("^C:/Saved",' + json.dumps(native_root + '/Saved') + ')) end; io.open=function(p,...) return open(path(p),...) end; os.rename=function(a,b) return rename(path(a),path(b)) end; os.remove=function(p) return remove(path(p)) end')
        name = 'C:/Saved'
        source = str(OVERLAY / 'Scripts/photo_folder.lua').replace('\\', '/')
        run('photos=dofile(' + json.dumps(source) + ')(' + json.dumps(str(scripts).replace('\\', '/') + '/') + '); photos.load(' + json.dumps(name) + ')')
        request = next(ipc.glob('request-*.txt'))
        self.assertEqual(request.read_text(), 'Prepare\n' + name + '/Screenshots/Windows/')
        request.with_name(request.name.replace('request-', 'reply-')).write_bytes(('OK\n' + name + '/Screenshots/Windows/').encode())
        request.unlink()
        (ipc / 'ready').write_text(str(int(__import__('time').time())))
        run('assert(photos.poll()==nil);assert(photos.prepare());assert(photos.choose()=="CHOOSE A PHOTO FOLDER")')
        choose = next(ipc.glob('request-*.txt'))
        selected = name + '/Selected/'
        choose.with_name(choose.name.replace('request-', 'reply-')).write_bytes(('OK\n' + selected).encode())
        choose.unlink()
        run('assert(photos.poll()=="PHOTO FOLDER UPDATED");assert(photos.directory()==' + json.dumps(selected) + ');assert(photos.prepare())')
        self.assertEqual((saved / 'VHOLUMEPhotoCamera.output-folder').read_text(), selected)
        run('assert(photos.choose()=="CHOOSE A PHOTO FOLDER")')
        choose = next(ipc.glob('request-*.txt'))
        choose.with_name(choose.name.replace('request-', 'reply-')).write_text('CANCELLED')
        choose.unlink()
        run('assert(photos.poll()=="PHOTO FOLDER UNCHANGED");assert(photos.directory()==' + json.dumps(selected) + ')')
        run('page=photos.playback();assert(page.status=="LOADING PHOTOS")')
        for action, path, reply in [('List', selected, 'new.png\nold.jpg'),
                                    ('Preview', selected + 'new.png', 'C:/cache/new.jpg')]:
            request = next(ipc.glob('request-*.txt'))
            self.assertEqual(request.read_text(), action + '\n' + path)
            request.with_name(request.name.replace('request-', 'reply-')).write_bytes(('OK\n' + reply).encode())
            request.unlink()
            run('photos.poll()')
            if action == 'List':
                run('assert(page.files[1]=="new.png" and page.files[2]=="old.jpg");assert(not page.preview())')
        run('assert(page.preview()=="C:/cache/new.jpg");page.close()')
        (ipc / 'ready').unlink()
        run('assert(not photos.prepare());assert(photos.open()=="USE THE LINUX STEAM LAUNCH OPTION")')


if __name__ == '__main__':
    unittest.main(verbosity=1)
