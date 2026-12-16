#!/usr/bin/env python3
"""The darwin partition's storage { } node for board.dts, from the GPT of the phone's first logical unit (4096-byte
blocks). storage.sh reads the table off the phone; this reads it from a file.

  storage.py GPT.bin                 print the node (GPT.bin: the unit's first blocks, LBA 0 on, or from LBA 1)
  storage.py GPT.bin BOARD.dts [DARWIN.json]
                                     ... and put it into BOARD.dts in place of the commented template (or an older node);
                                     and write DARWIN.json, what darwin/tools/darwin-write.py checks before it writes
"""
import json
import re
import struct
import sys
import uuid

BLOCK = 4096
# Inside darwin, in blocks of 4096 from its start (ios27/BUILDING.md, "The darwin partition"): the system image and the
# firmware container first, then the data volume to the end. The system part by darwin's size: (smallest darwin, where
# the data volume begins). 8 GiB hold a pruned system image only, 16 GiB the whole one.
LAYOUTS = ((40 << 30 >> 12, 16 << 30 >> 12), (0, 8 << 30 >> 12))
# the kernel may write from this many blocks before the data volume on (board.dts, write-first)
GAP = 54784


def layout(blocks):
    data_first = next(first for least, first in LAYOUTS if blocks >= least)
    return data_first - GAP, data_first


def darwin_entry(table):
    for base in (BLOCK, 0):                       # the file from LBA 0, or from LBA 1
        header = table[base:base + 92]
        if header[:8] == b'EFI PART':
            break
    else:
        sys.exit('storage.py: no GPT header (EFI PART) at LBA 1')
    entries_lba, count, size = struct.unpack_from('<QII', header, 72)
    at = base + (entries_lba - 1) * BLOCK
    for i in range(count):
        e = table[at + i * size: at + (i + 1) * size]
        if len(e) < 128:
            break
        name = e[56:128].decode('utf-16-le').split('\0', 1)[0]
        if name == 'darwin':
            first, last = struct.unpack_from('<QQ', e, 32)
            return str(uuid.UUID(bytes_le=e[0:16])).upper(), str(uuid.UUID(bytes_le=e[16:32])).upper(), first, last, i + 1
    sys.exit('storage.py: no partition named "darwin" in this table (BUILDING.md, "The darwin partition")')


def main():
    if len(sys.argv) not in (2, 3, 4):
        sys.exit(__doc__)
    type_guid, unique_guid, first, last, number = darwin_entry(open(sys.argv[1], 'rb').read())
    write_first, data_first = layout(last - first + 1)
    if last - first + 1 <= data_first:
        sys.exit(f'storage.py: darwin is {(last - first + 1) * BLOCK >> 30} GiB: too small (BUILDING.md wants 20 GiB or more)')
    node = (f'\tstorage {{\n\t\ttype-guid = "{type_guid}";\n\t\tunique-guid = "{unique_guid}";\n'
            f'\t\tfirst-lba = <{first}>;\n\t\tlast-lba = <{last}>;\n\t\twrite-first = <{write_first}>;\n\t}};\n')
    print(f'darwin: partition {number}, LBA {first}..{last} ({(last - first + 1) * BLOCK / 2**30:.1f} GiB)', file=sys.stderr)
    if len(sys.argv) == 2:
        sys.stdout.write(node)
        return
    dts = open(sys.argv[2]).read()
    template = re.compile(r'\t// storage \{\n(\t//.*\n)*?\t// \};\n')
    older = re.compile(r'\tstorage \{\n.*?\n\t\};\n', re.S)
    if template.search(dts):
        dts = template.sub(lambda m: node, dts, count=1)
    elif older.search(dts):
        dts = older.sub(lambda m: node, dts, count=1)
    else:
        sys.exit(f'storage.py: {sys.argv[2]} has neither the storage template nor a storage node')
    open(sys.argv[2], 'w').write(dts)
    print(f'storage.py: {sys.argv[2]}: storage {{ }} filled in', file=sys.stderr)
    if len(sys.argv) == 4:
        with open(sys.argv[3], 'w') as f:
            json.dump({'lun': 0, 'partition': number, 'first': first, 'last': last, 'type': type_guid,
                       'unique': unique_guid, 'node': f'/dev/block/sda{number}',
                       'system_end': write_first, 'data_first': data_first}, f, indent=1)
            f.write('\n')
        print(f'storage.py: {sys.argv[3]} written', file=sys.stderr)


main()
