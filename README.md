# mtprotoproxy

A fork of [alexbers/mtprotoproxy](https://github.com/alexbers/mtprotoproxy) with a fix for a
stale-pooled-connection bug that caused intermittent, hard-to-diagnose connection failures.

## The bug

`TgConnectionPool` keeps a pool of pre-opened outbound connections to each Telegram
datacenter (up to 64 per DC). Its only health check before handing out a pooled connection
was `writer.transport.is_closing()`.

When the *peer* (the Telegram DC) closes an idle pooled connection, that only marks the
**reader** at EOF — the transport itself doesn't consider itself closing, since the write
side is technically still open. So a half-dead, peer-closed connection would sail straight
through the pool's health check.

In `FAST_MODE` (the default), the code writes the client's handshake to that connection and
starts relaying immediately, without waiting for a response first. The write succeeds
(buffered locally, no immediate error). The relay's first read from the dead connection then
hits an instant EOF/reset — and that exception was silently swallowed
(`except (OSError, asyncio.IncompleteReadError): pass`), so the client connection just
vanished with no error logged anywhere.

Because the pool eagerly keeps many idle connections open per DC, they tend to go stale in
batches (opened around the same time, closed by the DC around the same time), which produced
a very specific and confusing symptom: a proxy that works perfectly for a while, then hits a
wall where every single new connection fails, until enough of the pool cycles out and it
recovers on its own.

## The fix

Two small changes in `mtprotoproxy.py`:

1. `TgConnectionPool.get_connection()` now also checks `reader.at_eof()` before handing out a
   pooled connection, so peer-closed connections get discarded and replaced with a fresh one
   instead of being handed to a client.
2. The relay loop's exception handler no longer silently swallows `OSError` /
   `IncompleteReadError` — it's logged, so any future failure of this kind is visible instead
   of invisible.

Confirmed live: after the fix, a batch of ~49 simultaneously-stale pooled connections got
discarded and transparently replaced in one shot, with zero client-visible failures — where
before, that exact moment was the start of a full outage until the next container restart.

## Usage

```yaml
services:
  mtprotoproxy:
    image: ghcr.io/m4hbod/mtprotoproxy:latest
    container_name: mtprotoproxy
    restart: unless-stopped
    network_mode: host
    volumes:
      - ./config.py:/home/tgproxy/config.py:ro
```

Copy `config.py.example` to `config.py` and fill in your own secret(s), then
`docker compose up -d`.

See upstream's [README](https://github.com/alexbers/mtprotoproxy) for full configuration
options — this fork only changes the connection-pool behavior described above.

## License

MIT, see [LICENSE](LICENSE). Original work Copyright (c) 2018 Alexander Bersenev.
