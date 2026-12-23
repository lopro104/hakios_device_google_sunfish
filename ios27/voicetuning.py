#!/usr/bin/env python3
"""voicetuning.py ACDB_DIR OUT: a phone call's microphone tuning, from the phone's own acdb files (Android's
/vendor/etc/acdbdata), for the kernel's audio DSP driver. OUT holds Google's values: never commit or share it.

OUT, little endian words: "HVT1", the topology (id, its record's size, the record as AVCS_CMD_REGISTER_TOPOLOGIES takes
it: a count of 1 and the record), the number of sets, then per set: speaker (0 earpiece, 1 loudspeaker), sampling rate,
number of parameters, and per parameter: module, instance, parameter, size, the bytes (filled up to a word).
"""
import os
import struct
import sys

TOPOLOGY = 0x10000003                   # one microphone: echo canceller and noise suppression (VOICE_TX_SMECNS_V2)
CANCELLER = 0x10F31                     # its canceller: tells the microphone's settings from the speaker's
TABLE = 0x132AC                         # the topologies as Android's libaudcal hands them to the DSP, byte for byte ("V3")
SETS = ((0, 'Handset_cal.acdb', 4, 7), (1, 'Speaker_cal.acdb', 11, 14))
NETWORK, FEATURE = 0x11361, 0x10FC0     # one network's general row: the microphone's settings are the same for all of them
RATES = (8000, 16000)                   # the higher ones have 16000's


class Acdb:
    def __init__(self, path):
        with open(path, 'rb') as f:
            self.b = f.read()
        if self.b[:8] != b'QCMSNDDB':
            sys.exit(f'{path}: not an acdb file')
        self.c, at = {}, 32
        while at + 12 <= len(self.b):
            name, size = self.b[at:at + 8].decode('latin1').strip(), self.u(at + 8)
            if at + 12 + size > len(self.b):
                sys.exit(f'{path}: section {name!r} runs past the end')
            self.c[name] = (at + 12, size)
            at += 12 + size

    def u(self, at):
        return struct.unpack_from('<I', self.b, at)[0]

    def rows(self, name, width):
        at = self.c[name][0]
        return [struct.unpack_from(f'<{width}I', self.b, at + 4 + 4 * width * i) for i in range(self.u(at))]

    def blob(self, offset):
        at = self.c['DATAPOOL'][0] + offset
        return self.b[at + 4:at + 4 + self.u(at)]


def topology(path):
    """TOPOLOGY's record: a version, its id, where it may run, its number of modules, and each one's id and instance.
    (Property 0x12E47 has the same list in the form of older DSPs, which this one refuses: 0x2, bad parameter.)"""
    a = Acdb(path)
    offset = dict(a.rows('GPROPLUT', 2)).get(TABLE)
    if offset is None:
        sys.exit(f'{path}: no topologies ({TABLE:#x})')
    table = a.blob(offset)
    at = 4
    for _ in range(struct.unpack_from('<I', table)[0]):
        _, name, _, count = struct.unpack_from('<4I', table, at)
        end = at + 16 + 8 * count
        if name == TOPOLOGY:
            modules = [struct.unpack_from('<I', table, at + 16 + 8 * m)[0] for m in range(count)]
            if CANCELLER not in modules:
                sys.exit(f'{path}: {TOPOLOGY:#x} is without its canceller')
            return table[at:end], modules
        at = end
    sys.exit(f'{path}: no topology {TOPOLOGY:#x}')


def settings(path, tx, rx, rate, modules):
    a = Acdb(path)
    row = [r for r in a.rows('VSTILUT0', 6) if r[:4] == (tx, rx, 48000, 48000)]
    if not row:
        sys.exit(f'{path}: nothing for microphone {tx} with speaker {rx}')
    at = a.c['VSTIOFST'][0] + row[0][4]
    names, values = a.c['VSTICDFT'][0], a.c['VSTICDOT'][0]
    for i, column in enumerate(a.rows('VSTICVD0', 7)[:a.u(at)]):
        if column[0] != NETWORK or column[1] != rate or column[2] != 0 or column[5] != FEATURE:
            continue
        n, v = names + a.u(at + 4 + 8 * i), values + a.u(at + 8 + 8 * i)
        if a.u(n) != a.u(v):
            sys.exit(f'{path}: {a.u(n)} names for {a.u(v)} values')
        out = [struct.unpack_from('<3I', a.b, n + 4 + 12 * k) + (a.blob(a.u(v + 4 + 4 * k)),) for k in range(a.u(n))]
        if any(p[0] == CANCELLER for p in out):
            return [p for p in out if p[0] in modules]
    sys.exit(f'{path}: no canceller settings for microphone {tx} at {rate} Hz')


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    record, modules = topology(os.path.join(sys.argv[1], 'Global_cal.acdb'))
    out = [b'HVT1', struct.pack('<3I', TOPOLOGY, 4 + len(record), 1), record, struct.pack('<I', len(SETS) * len(RATES))]
    for speaker, name, tx, rx in SETS:
        for rate in RATES:
            params = settings(os.path.join(sys.argv[1], name), tx, rx, rate, modules)
            out.append(struct.pack('<3I', speaker, rate, len(params)))
            for module, instance, param, data in params:
                out.append(struct.pack('<4I', module, instance, param, len(data)) + data + bytes(-len(data) % 4))
            print(f'{name}: microphone {tx}, speaker {rx}, {rate} Hz: {len(params)} settings, the longest {max(len(p[3]) for p in params)} bytes')
    with open(sys.argv[2], 'wb') as f:
        f.write(b''.join(out))


if __name__ == '__main__':
    main()
