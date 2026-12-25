"""Extension declarations use the same segment boundaries as Define."""
import json
from pathlib import Path
import unittest
from unittest.mock import patch

from tools import generate_meta as meta


class ScopedHints(unittest.TestCase):
    def test_distinct_segments_and_utf8(self):
        names = [('a.b', 'c'), ('a', 'b.c'), ('a-b%', '字')]
        payload = {'packages': [dict(scope=s, name=n, type='demo.T') for s, n in names]}
        with patch.object(Path, 'read_text', return_value=json.dumps(payload)):
            packages = meta.merge_declarations({}, ['one', 'two'])
        self.assertEqual(list(packages), ['ext.a%2Eb.c', 'ext.a.b%2Ec', 'ext.a-b%25.%E5%AD%97'])
        aliases = [meta.extension_alias(name) for name in packages]
        self.assertEqual(len(set(aliases)), 3)
        for alias, pair in zip(aliases, names):
            self.assertEqual(tuple(bytes.fromhex(s).decode() for s in alias.split('_')[1:]), pair)

    def test_conflict_and_legacy_name(self):
        item = dict(scope='test', name='name', type='example.Type')
        for invalid in (dict(item, type='other.Type'), dict(item, name='ext'),
                        dict(item, name='player'), dict(item, name='player.'),
                        dict(item, name='player..good'), dict(name='old', type='example.Type')):
            payload = {'packages': [item, invalid]}
            with patch.object(Path, 'read_text', return_value=json.dumps(payload)):
                with self.assertRaises(ValueError):
                    meta.merge_declarations({'player': 'package'}, ['input'])

    def test_render_preserves_scoped_package_literals_and_third_party_types(self):
        output = meta.render({
            'ext.elxosc.labels': 'myelxosc.Models',
            'ext.test.tools': 'myelxosc.Models'
        })
        self.assertIn("---@overload fun(name: 'ext.elxosc.labels'): meta.ext_656c786f7363_6c6162656c73", output)
        self.assertIn("---@overload fun(name: 'ext.test.tools'): meta.ext_74657374_746f6f6c73", output)
        self.assertIn("---@field ['ext.elxosc.labels'] meta.ext_656c786f7363_6c6162656c73", output)
        self.assertIn('---@alias meta.ext_656c786f7363_6c6162656c73 myelxosc.Models', output)
