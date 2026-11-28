#!/usr/bin/env python3
"""Test the ticker pipeline without Wayland or HTTP."""
from pathlib import Path
import os
import runpy
import select
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1] / 'dwlb-status'


class TickerTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix='status-ticker-')
        self.addCleanup(directory.cleanup)
        self.temp = Path(directory.name)
        self.env = dict(os.environ, PATH=f'{self.temp}:{os.environ["PATH"]}',
                        FETCH_LOG=str(self.temp / 'fetches'))
        self.pending = b''
        for name in ('curl', 'pamixer', 'pactl', 'busctl', 'airpods', 'bluetoothctl',
                     'switch-theme', 'nmcli'):
            self.helper(name, 'exit 1\n')

    def helper(self, name, body):
        path = self.temp / name
        path.write_text('#!/bin/sh\n' + body)
        path.chmod(0o755)

    def start(self, *args):
        self.process = subprocess.Popen([str(ROOT / 'dwlb-status'), *args],
                                        env=self.env, stdout=subprocess.PIPE,
                                        start_new_session=True)
        self.addCleanup(self.stop)

    def stop(self):
        os.killpg(self.process.pid, signal.SIGTERM)
        self.process.wait(timeout=5)
        self.process.stdout.close()

    def frame(self, predicate, timeout=3):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            while b'\n' in self.pending:
                raw, self.pending = self.pending.split(b'\n', 1)
                self.assertLessEqual(len(raw), 2045)
                line = raw.decode('utf-8', errors='strict')
                if predicate(line):
                    return line
            if select.select([self.process.stdout], [], [],
                             max(0, deadline - time.monotonic()))[0]:
                chunk = os.read(self.process.stdout.fileno(), 65536)
                self.assertTrue(chunk, 'dwlb-status exited early')
                self.pending += chunk
        self.fail('No matching status frame')

    def test_generic_tickers_scroll_wrap_and_retain_last_good_text(self):
        self.helper('test-feed', 'echo call >> "$FETCH_LOG"\n'
                    '[ "$(wc -l < "$FETCH_LOG")" -eq 1 ] || exit 1\n'
                    'printf "a界^bc\\n"\n')
        self.start('--ticker', 'Demo', '4', '70', '1', 'test-feed',
                   '--ticker', 'Short^', '4', '80', '60', 'printf ok')

        self.frame(lambda s: 'Demo a界^^ Short^^ ok  ' in s)
        self.frame(lambda s: 'Demo 界^^b Short^^ ok  ' in s)
        self.frame(lambda s: 'Demo ^^bc  Short^^ ok  ' in s)
        self.frame(lambda s: 'Demo |  a' in s or 'Demo |   ' in s)
        self.frame(lambda s: 'Demo a界^^' in s)
        self.frame(lambda s: 'Demo ' in s and
                   (self.temp / 'fetches').read_text().count('call') >= 2)

    def test_hacker_news_expands_and_collapses_without_losing_headline_links(self):
        self.helper('dwlb-status-hacker-news',
                    'echo call >> "$FETCH_LOG"\n'
                    'sleep .3\n'
                    'printf "123\\tHeadline one ^title\\n456\\tHeadline two\\n'
                    '1)^lm(echo bad)\\tInvalid story\\n"\n')
        self.start('--hacker-news')
        toggle = '^lm(dwlb-status --signal 6)📰^lm()'
        self.assertTrue(self.frame(lambda _: True).startswith(toggle + ' '))
        os.kill(self.process.pid, signal.SIGRTMIN + 6)
        prefix = toggle + ' ^lm(dwlb-status-hacker-news --open 123)'
        first_frame = self.frame(lambda s: s.startswith(prefix + 'Headline one'))
        self.assertIn('^^title^lm() • ^lm(dwlb-status-hacker-news --open 456)Headline', first_frame)
        self.assertNotIn('echo bad', first_frame)
        self.frame(lambda s: s.startswith(prefix + 'eadline one'))
        os.kill(self.process.pid, signal.SIGRTMIN + 6)
        self.frame(lambda s: s.startswith(toggle + ' ') and '--open' not in s)
        os.kill(self.process.pid, signal.SIGRTMIN + 6)
        self.frame(lambda s: s.startswith(toggle + ' ^lm(dwlb-status-hacker-news --open '))
        self.assertEqual((self.temp / 'fetches').read_text(), 'call\n')

    def test_hacker_news_feed_uses_top_four_in_rank_order(self):
        from unittest.mock import patch

        helper = runpy.run_path(str(ROOT / 'dwlb-status-hacker-news'))
        stories = helper['top_stories']
        titles = {'12': '  Title\none  ', '4': '世界 ^two',
                  '71': 'Third &amp; more', '8': 'Fourth'}
        with patch.dict(stories.__globals__, fetch_json=lambda _: [12, 4, 71, 8, 5],
                        fetch_item=lambda story_id: {'title': titles[story_id]}):
            ranked = stories()
        self.assertEqual(helper['feed_text'](ranked, True),
                         '12\tTitle one\n4\t世界 ^two\n71\tThird & more\n8\tFourth')
        self.assertEqual(helper['feed_text'](ranked, False),
                         'Title one  •  世界 ^two  •  Third & more  •  Fourth')

    def test_hacker_news_click_opens_article_or_discussion(self):
        from unittest.mock import patch

        open_story = runpy.run_path(str(ROOT / 'dwlb-status-hacker-news'))['open_story']
        fallback = 'https://news.ycombinator.com/item?id=123'
        for url, expected in [('https://example.org/a?x=1&y=2', 'https://example.org/a?x=1&y=2'),
                              ('javascript:alert(1)', fallback), (None, fallback)]:
            with patch.dict(open_story.__globals__, fetch_json=lambda _: {'url': url}), \
                    patch('os.execlp') as browser:
                open_story('123')
                browser.assert_called_once_with('xdg-open', 'xdg-open', expected)

    def test_invalid_width(self):
        result = subprocess.run([str(ROOT / 'dwlb-status'), '--ticker',
                                 'Demo', '0', '100', '5', 'true'],
                                capture_output=True, timeout=2)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b'Usage:', result.stderr)

    def test_music_status_uses_all_players_and_ignores_untagged_audio(self):
        status = self.temp / 'player-status'
        status.write_text('Playing\n')
        self.helper('busctl', f'''case "$*" in
*list) printf 'org.mpris.MediaPlayer2.paused\\norg.mpris.MediaPlayer2.other\\n' ;;
*paused*) printf 's "Paused"\\n' ;;
*) printf 's "%s"\\n' "$(cat "{status}")" ;;
esac
''')
        # An unrelated browser stream is uncorked throughout the test.
        self.helper('pactl', "printf 'Sink Input #1\\n Corked: no\\n Mute: no\\n'\n")
        self.start()
        first = self.frame(lambda s: '^fg(FABA17)' in s)
        self.frame(lambda s: '^fg(FABA17)' in s and
                   s.split('^fg(FABA17)', 1)[1].split('^fg()', 1)[0] !=
                   first.split('^fg(FABA17)', 1)[1].split('^fg()', 1)[0])
        status.write_text('Paused\n')
        self.frame(lambda s: '^fg(FABA17)' not in s)

    def test_music_status_falls_back_to_tagged_stream_without_mpris(self):
        self.helper('pactl', '''printf 'Sink Input #1\\n Corked: no\\n Mute: no\\n'
printf 'Sink Input #2\\n Corked: no\\n Mute: yes\\n media.role = "music"\\n'
printf 'Sink Input #3\\n Corked: no\\n Mute: no\\n media.role = "music"\\n'
''')
        self.start()
        self.frame(lambda s: '^fg(FABA17)' in s)
        self.helper('pactl', '''printf 'Sink Input #1\\n Corked: no\\n Mute: no\\n'
printf 'Sink Input #2\\n Corked: no\\n Mute: yes\\n media.role = "music"\\n'
''')
        self.frame(lambda s: '^fg(FABA17)' not in s)


if __name__ == '__main__':
    unittest.main()
