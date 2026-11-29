# dwlb-status tickers

The ticker scrolls right to left inside the existing dwlb status line. It works
with the existing `dwlb -status-stdin` protocol; no dwlb patch is needed.

## Hacker News

Install the updated status binary and its Python 3 feed helper:

```sh
make -C dwlb-status install
```

The tracked `relaunch_statusbar.sh` scripts enable it by default. If you
maintain your own launcher, use this status pipeline:

```sh
dwlb-status --hacker-news | dwlb -status-stdin all &
```

The ticker starts collapsed to 📰 at the left edge of the status section.
Click 📰 to show the scrolling top four headlines in a 30-column window.
Click 📰 again to collapse it. Click a headline
to open the article in your default browser, or its Hacker News discussion
when there’s no article link. The text moves every 130 ms and refreshes every
15 minutes, even when collapsed. If the network fails, the last successful
headlines remain available.

## Other applets

```sh
dwlb-status --ticker 'NEWS' 26 140 300 'timeout 8s my-news-applet' |
    dwlb -status-stdin all
```

`--ticker LABEL COLUMNS STEP_MS REFRESH_SECONDS COMMAND` takes a trusted
local shell command. Have it print plain UTF-8 on stdout and exit successfully.
Whitespace is folded onto one line, and text is displayed literally rather
than as dwlb markup. Short text stays still; long text loops with a gap.
Width is measured in text columns, not pixels, so a monospace bar font
works best. Use an empty label to omit the prefix.

You can combine up to four tickers, including `--hacker-news`. Narrower
windows help on small monitors. Commands refresh independently in the
background; use a timeout for providers that might hang. To customize the
Hacker News width or timing, use `dwlb-status-hacker-news` as the command in
your own `--ticker` option.

Run `make -C dwlb-status test` for offline ticker tests.

## Music indicator

The equalizer appears when any desktop MPRIS player reports `Playing`.
If none reports a playback state, it falls back to unmuted, uncorked
PulseAudio/PipeWire streams explicitly tagged `music`. Untagged audio alone
does not trigger it. Playback is checked in the background about once a
second, independently of the equalizer animation.
