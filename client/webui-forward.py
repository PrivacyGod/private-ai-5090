#!/usr/bin/env python3
"""Relay port 443 on this Mac to the AI machine's chat page, through the userspace Tailscale SOCKS5 proxy."""
import asyncio, ipaddress, struct, sys
TARGET, PORT, SOCKS = sys.argv[1], 443, ("127.0.0.1", 1055)

async def pipe(r, w):
    try:
        while data := await r.read(65536):
            w.write(data); await w.drain()
    except Exception:
        pass
    finally:
        try: w.close()
        except Exception: pass

async def handle(cr, cw):
    # macOS only lets a normal user open port 443 on all addresses, so refuse anything that isn't this Mac itself.
    if cw.get_extra_info("peername")[0] not in ("127.0.0.1", "::1"):
        cw.close(); return
    try:
        sr, sw = await asyncio.wait_for(asyncio.open_connection(*SOCKS), 10)
        sw.write(b"\x05\x01\x00"); await sw.drain()
        await sr.readexactly(2)
        sw.write(b"\x05\x01\x00\x01" + ipaddress.ip_address(TARGET).packed + struct.pack(">H", PORT)); await sw.drain()
        if (await asyncio.wait_for(sr.readexactly(10), 30))[1] != 0:
            raise OSError("socks connect failed")
    except Exception:
        cw.close(); return
    await asyncio.gather(pipe(cr, sw), pipe(sr, cw))

async def main():
    async with await asyncio.start_server(handle, "0.0.0.0", 443) as srv:
        await srv.serve_forever()
asyncio.run(main())
