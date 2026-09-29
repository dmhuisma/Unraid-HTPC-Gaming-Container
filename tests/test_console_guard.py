"""Lifecycle tests with fake console devices; never issue host console ioctls."""
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import signal
import sys
import tempfile
import unittest
from unittest.mock import patch

SOURCE = Path(__file__).resolve().parents[1] / 'rootfs/usr/local/libexec/htpc-console-guard'
loader = importlib.machinery.SourceFileLoader('console_guard', str(SOURCE))
spec = importlib.util.spec_from_loader(loader.name, loader)
guard = importlib.util.module_from_spec(spec)
loader.exec_module(guard)


class ConsoleGuardTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.state = root / 'state'
        self.state.mkdir()
        (root / 'tty1').touch()
        (root / 'active').write_text('tty1\n')
        self.mode = 3
        self.events = []
        for name, value in [('STATE_DIR', self.state), ('HOST_DEV', root),
                            ('ACTIVE_VT', root / 'active')]:
            patcher = patch.object(guard, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        patcher = patch.object(guard, 'get_mode', side_effect=lambda fd: self.mode)
        patcher.start()
        self.addCleanup(patcher.stop)
        patcher = patch.object(guard, 'set_mode', side_effect=self.set_mode)
        patcher.start()
        self.addCleanup(patcher.stop)
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            self.addCleanup(signal.signal, sig, signal.getsignal(sig))

    def set_mode(self, fd, mode):
        # Recovery must already be on disk before input is disabled.
        if mode == guard.K_OFF:
            self.assertEqual(json.loads((self.state / 'keyboard.json').read_text())['mode'], self.mode)
        self.mode = mode
        self.events.append(mode)

    def test_restores_each_supported_original_mode(self):
        for mode in range(4):
            self.mode = mode
            guard.suppress()
            self.assertEqual(self.mode, 4)
            guard.restore()
            self.assertEqual(self.mode, mode)
            self.assertFalse((self.state / 'keyboard.json').exists())

    def test_normal_exit_and_exit_status(self):
        self.assertEqual(guard.run([sys.executable, '-c', 'raise SystemExit(7)']), 7)
        self.assertEqual(self.events, [4, 3])

    def test_launch_failure_restores_console(self):
        with self.assertRaises(FileNotFoundError):
            guard.run(['/no/such/desktop'])
        self.assertEqual(self.events, [4, 3])

    def test_sigterm_forwarded_and_console_restored(self):
        code = 'import os,signal,time; os.kill(os.getppid(),signal.SIGTERM); time.sleep(10)'
        self.assertEqual(guard.run([sys.executable, '-c', code]), 143)
        self.assertEqual(self.events, [4, 3])

    def test_recovers_saved_state_before_next_desktop(self):
        guard.suppress()  # Simulate a previous guard killed without cleanup.
        self.assertEqual(guard.run([sys.executable, '-c', 'pass']), 0)
        self.assertEqual(self.events, [4, 3, 4, 3])

    def test_failure_to_disable_does_not_launch_desktop(self):
        with patch.object(guard, 'set_mode', side_effect=[PermissionError('denied'), None]), \
                patch.object(guard.subprocess, 'Popen') as launch:
            with self.assertRaises(PermissionError):
                guard.run(['desktop'])
            launch.assert_not_called()
        self.assertFalse((self.state / 'keyboard.json').exists())

    def test_failed_restore_retains_recovery_state(self):
        guard.suppress()
        with patch.object(guard, 'set_mode', side_effect=PermissionError('denied')):
            with self.assertRaises(PermissionError):
                guard.restore()
        self.assertTrue((self.state / 'keyboard.json').exists())
        guard.restore()
        self.assertEqual(self.mode, 3)

    def test_unknown_original_mode_is_not_overwritten(self):
        self.mode = 4
        with self.assertRaises(RuntimeError):
            guard.suppress()
        self.assertFalse((self.state / 'keyboard.json').exists())

    def test_rejects_invalid_console_path(self):
        guard.ACTIVE_VT.write_text('../console')
        with self.assertRaises(ValueError):
            guard.suppress()
        self.assertFalse(self.events)

    def test_restore_without_state_is_harmless(self):
        guard.restore()
        self.assertFalse(self.events)


if __name__ == '__main__':
    unittest.main()
