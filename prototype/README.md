# Linux filesystem read probe

The probe exercises a Linux file read from a 32-bit Windows process running
under Wine. The Linux helper serves one explicitly selected file on an
ephemeral loopback port. The reusable Win32 client sends an offset and a byte
count and returns the bytes read or an error. The smoke executable checks a
known byte range and a read past EOF.

## Run the smoke test

Build with an i686 MinGW toolchain and prepare the fixture:

```sh
i686-w64-mingw32-gcc -std=c11 -O2 -Wall -Wextra -Werror -static \
  prototype/read-probe.c prototype/host-read.c -lws2_32 \
  -o /tmp/trl-read-probe.exe
probe_dir=$(mktemp -d)
printf 'TR7Linux filesystem\n' > "$probe_dir/fixture"
python3 prototype/host.py "$probe_dir/fixture"
```

In another terminal, use the port printed by the helper:

```sh
wine /tmp/trl-read-probe.exe PORT
```

The probe exits with status 0 after checking the range and EOF results.
To exercise a failure, remove the temporary fixture while the helper
is running and rerun the probe. It should report two failures and exit 1.
Stop the helper with Ctrl-C.

## ModLoader integration

The standalone probe establishes the transport and positional reads.
A future adapter at the verified TR7 filesystem interface can use
`tr7_read_from_host` for one selected loose asset. It needs to preserve
the engine's request sizing, submission, and receiver callbacks. Other
assets and failed overrides should follow the existing filesystem path.
The helper handles one request per connection and caps reads at 64 KiB.
Its loopback protocol is intended for a local development experiment.
