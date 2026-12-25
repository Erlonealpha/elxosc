"""Generate development-only Define hints from the owning runtime catalogs."""
import argparse
import json
from pathlib import Path
import re
import sys
from urllib.parse import unquote_to_bytes

ROOT = Path(__file__).resolve().parents[1]
TYPE = re.compile(r'[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*(?:\[\])?'
                  r'(?:\s*&\s*[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*(?:\[\])?)*\Z')


def package_types(root=ROOT):
    """Keep package names and module types tied to explicit production declarations."""
    packages = {}
    for owner in ('lib', 'player', 'define'):
        path = root / owner / 'package_catalog.lua'
        content = path.read_text(encoding='utf-8')
        declarations = re.findall(r"(?:exports\.)?export\('([^']+)', require '([^']+)'\)", content)
        declarations += [(name, name) for name in re.findall(r"(?:exports\.)?export\('([^']+)', M\)", content)]
        for name, source in declarations:
            if name in packages:
                raise ValueError(f'{path}: duplicate package {name}')
            module_type = f'elxosc.mod.{source}'
            relative = source.replace('.', '/')
            candidates = [root / f'{relative}.lua', root / relative / 'init.lua',
                          root / 'lib' / f'{relative}.lua', root / 'lib' / relative / 'init.lua']
            module_path = next((candidate for candidate in candidates if candidate.is_file()), None)
            if module_path is None:
                raise ValueError(f'{path}: missing source {source}')
            module_content = module_path.read_text(encoding='utf-8')
            namespace = re.search(r'^---@namespace\s+(\S+)', module_content, re.M)
            source_declarations = re.findall(r'^---@(?:class|alias)\s+([^\s:<]+)', module_content, re.M)
            declared_types = {f'{namespace.group(1)}.{name}' if namespace else name
                              for name in source_declarations}
            if module_type not in declared_types:
                raise ValueError(f'{module_path}: missing module type {module_type}')
            packages[name] = module_type
    packages['player'] = 'elxosc.host.PlayerPackage'
    packages['mp'] = 'elxosc.host.MpPackage'
    packages['config'] = 'elxosc.host.ConfigPackage'
    packages['i18n'] = 'elxosc.host.I18nPackage'
    packages['std'] = 'elxstd'
    return packages


def segment(value):
    if not isinstance(value, str) or not value or any(ord(c) < 32 or ord(c) == 127 for c in value):
        raise ValueError(f'invalid extension name segment: {value!r}')
    return ''.join(chr(b) if b in b'_-' or (b < 128 and chr(b).isalnum()) else f'%{b:02X}'
                   for b in value.encode('utf-8'))


def extension_alias(name):
    prefix, scope, local = name.split('.')
    return f'meta.{prefix}_{unquote_to_bytes(scope).hex()}_{unquote_to_bytes(local).hex()}'


def local_annotation(line):
    """Shorten elxosc type references without changing literal package names."""
    output = []
    index = 0
    quote = None
    escaped = False
    while index < len(line):
        char = line[index]
        if quote:
            output.append(char)
            if escaped:
                escaped = False
            elif char == '\\':
                escaped = True
            elif char == quote:
                quote = None
            index += 1
        elif char in ('"', "'"):
            quote = char
            output.append(char)
            index += 1
        elif line.startswith('elxosc.', index) and (index == 0 or not (line[index - 1].isalnum()
                                                                         or line[index - 1] == '_')):
            index += len('elxosc.')
        else:
            output.append(char)
            index += 1
    return ''.join(output)


def merge_declarations(packages, paths):
    merged = dict(packages)
    for path in paths:
        value = json.loads(Path(path).read_text(encoding='utf-8'))
        if not isinstance(value, dict) or set(value) != {'packages'} or not isinstance(value['packages'], list):
            raise ValueError(f'{path}: expected a packages array')
        for index, declaration in enumerate(value['packages'], 1):
            label = f'{path}: packages[{index}]'
            if not isinstance(declaration, dict) or set(declaration) != {'scope', 'name', 'type'}:
                raise ValueError(f'{label}: expected scope, local name and type')
            local, type_name = declaration['name'], declaration['type']
            if isinstance(local, str) and any(local == key or local.startswith(key + '.')
                                              for key in (*packages, 'ext')):
                raise ValueError(f'{label}: reserved package name {local!r}')
            name = f"ext.{segment(declaration['scope'])}.{segment(local)}"
            if not isinstance(type_name, str) or not TYPE.fullmatch(type_name):
                raise ValueError(f'{label}: type must be a named type or an intersection of named/array types')
            type_name = ' & '.join(part.strip() for part in type_name.split('&'))
            if name in merged and merged[name] != type_name:
                raise ValueError(f'{label}: package {name!r} conflicts: {merged[name]} versus {type_name}')
            merged[name] = type_name
    return merged


def render(packages, root=ROOT):
    lines = [
        '---@meta no-require',
        '-- Generated by tools/generate_meta.py; editor support only, never require this file.',
        '',
        '---@namespace elxosc',
        '---@using elxosc',
        '',
    ]
    aliases = {name: extension_alias(name) for name in packages if name.startswith('ext.')}
    lines += [f'---@alias {alias} {packages[name]}' for name, alias in aliases.items()]
    lines.append('---@class meta.Packages')
    packages = {name: aliases.get(name, value) for name, value in packages.items()}
    lines += [f"---@field ['{name}'] {type_name}" for name, type_name in packages.items()]
    lines += [
        '',
        '--- Describes names available in a Define payload, without declaring editor globals.',
        '---@class meta.Builtins : mod.host.builtins',
        'local Builtins = {}',
        '',
        '--- Returns a scoped shallow package without adding fields to the payload environment.',
        '--- Nonliteral/dynamic names have only a table fallback; declare their type for field hints.',
        '---@param name string',
        '---@return table',
    ]
    lines += [f"---@overload fun(name: '{name}'): {type_name}" for name, type_name in packages.items()]
    lines += [
        'function Builtins.import_as(name)',
        'end',
        '',
        '--- Injects members into this scope; it returns no package. Prefer import_as for local hints.',
        '---@param name string',
        'function Builtins.import(name)',
        'end',
        '',
        '--- Define require is the returning import_as alias, not the framework source loader.',
        'Builtins.require = Builtins.import_as',
        '',
        '--- Returns an isolated declaration snapshot during initialization.',
        '---@param scope string',
        '---@return elxosc.define.Declaration?',
        'function Builtins.declared(scope)',
        'end',
        '',
        '--- Publishes a shallow export snapshot under the active scope and local name.',
        '---@param name string',
        '---@param exports table',
        'function Builtins.mod(name, exports)',
        'end',
        '',
        '---@overload fun(binding: elxosc.define.DeferredBinding)',
        '---@param id string',
        '---@param widget elxosc.Widget',
        '---@param opts elxosc.define.SpecOptions?',
        'function Builtins.bind(id, widget, opts)',
        'end',
        '',
        '---@param ... any',
        'function Builtins.print(...)',
        'end',
        '',
    ]
    content = (root / 'host/builtins.lua').read_text(encoding='utf-8')
    entries = re.findall(r'^    ([A-Za-z_][A-Za-z0-9_]*) = ', content, re.M)
    if len(entries) != len(set(entries)):
        raise ValueError('host/builtins.lua: duplicate default name')
    # Inheritance reuses selected exports; factory annotations retain name templates.
    dsl = (root / 'define/src/dsl.lua').read_text(encoding='utf-8')
    for name in entries:
        if name in ('new_widget', 'new_state'):
            # Indexed function aliases lose name-template constraints in the analyzer.
            # Reuse the source factory annotations verbatim for the table member.
            doc = re.search(r'(---@generic[^\n]*\n(?:---@[^\n]*\n)+)function M\.' + name + r'\(', dsl)
            if doc is None:
                raise ValueError(f'define/src/dsl.lua: missing factory signature for {name}')
            lines += [doc.group(1).rstrip(), f'function Builtins.{name}(name, parent)', 'end', '']
    return '\n'.join(local_annotation(line) if line.startswith('---@')
                     and not line.startswith(('---@namespace ', '---@using '))
                     else line for line in lines).rstrip() + '\n'


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--declarations', type=Path, action='append', default=[],
                        help='extension package/type JSON; repeat in composition order')
    parser.add_argument('--output', type=Path, default=ROOT / 'meta/elxosc.lua')
    parser.add_argument('--check', action='store_true', help='check an existing generated file without writing')
    args = parser.parse_args(argv)
    try:
        packages = merge_declarations(package_types(), args.declarations)
        output = render(packages)
        if args.check:
            if not args.output.is_file() or args.output.read_text(encoding='utf-8') != output:
                raise ValueError(f'{args.output}: generated metadata is out of date')
        else:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(output, encoding='utf-8', newline='\n')
    except (OSError, ValueError) as error:
        print(error, file=sys.stderr)
        return 1
    print(f'{len(packages)} package types; {args.output.name} {"checked" if args.check else "generated"}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
