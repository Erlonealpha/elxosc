-- Locale, per-key fallback and inherited resource lifetime.
---@using elxosc
local F = require 'framework'
local std = require 'elxlibs.std'
local foundation = require 'foundation'
local widgets = require 'widgets'
local material = require 'material'
local render_owner = require 'src.render.render_owner'
local constraints = require 'src.layout.constraints'
local Locale = foundation.Locale
local Localizations = widgets.Localizations
local Delegate = widgets.LocalizationsDelegate
local Actions = material.MaterialLocalizations

F.section('Localizations')

F.test('Material actions and status messages have built-in Simplified Chinese translations', function ()
    local catalog = Actions.catalog()
    for key in pairs(catalog.en) do
        F.ok(catalog['zh-Hans'][key] ~= nil, 'missing Simplified Chinese key: ' .. key)
    end
end)

F.test('Locale canonicalization, script preference and strict malformed tags', function ()
    F.eq(Locale, require('src.foundation.locale').Locale, 'source identity')
    F.eq(Localizations, require('src.widgets.localizations').Localizations, 'provider identity')
    F.eq(Actions, require('src.material.localizations').MaterialLocalizations, 'material identity')
    F.ok(Locale('EN_us') == Locale('en-US'), 'normalized value equality')
    for tag, expected in pairs({
        zh = 'zh,zh-Hans,en',
        zh_TW = 'zh-TW,zh-Hant,zh,en',
        zh_hans_HK = 'zh-Hans-HK,zh-Hans,zh,en',
        fr_CA = 'fr-CA,fr,en',
        es_419 = 'es-419,es,en',
        en = 'en'
    }) do
        F.eq(table.concat(Locale(tag):candidates(), ','), expected, tag)
    end
    for _, tag in ipairs({ '', 'auto', 'fr--CA', 'en-', '_en', 'en-USA', 'en-US-Latn', '../fr', 'x' }) do
        F.eq(Locale.normalize(tag), nil, 'invalid tag ' .. tag)
    end
    F.raises(function () Locale('en--US') end, 'invalid locale', 'constructor rejects invalid tags')
end)

F.test('direct coverage is independent of display fallback and caller mutation', function ()
    local messages = { a = '{count} / {count} {{ok}}', b = 'bad {n}', c = '}', retired = 'Obsolete' }
    local delegate = Delegate({
        domain = 'sample',
        locales = {
            en = { a = 'Count {count}', b = 'B', c = 'C', d = 'D' },
            fr = { b = 'Bravo' },
            ['fr-CA'] = { d = 'Québec' }
        },
        overrides = { fr = messages, en = { c = 'custom', d = 'other' } }
    })
    messages.a = 'changed'
    local locale = Locale('fr-CA')
    local tr = delegate:translator(locale)
    F.eq(tr('a', { count = 1 }), '1 / 1 {ok}', 'bound translator applies the regional fallback')
    F.eq(tr('a', { count = 2 }), '2 / 2 {ok}', 'new arguments for the same key')
    F.eq(tr('unknown', nil, 'First'), 'First', 'explicit fallback for first call')
    F.eq(tr('unknown', nil, 'Second'), 'Second', 'literal fallback is not cached')
    F.eq(tr('unknown'), 'unknown', 'missing message defaults to its key')
    F.raises(function () tr('a') end, 'argument', 'required even after successful interpolation')
    F.eq(delegate:translate(locale, 'a', { count = '%{count}' }), '%{count} / %{count} {ok}', 'literal interpolation')
    F.eq(delegate:translate(locale, 'b'), 'Bravo', 'invalid override falls back to same language')
    F.eq(delegate:translate(locale, 'c'), 'custom', 'override on fallback locale')
    F.eq(delegate:translate(locale, 'd'), 'Québec', 'regional before fallback')
    F.eq(delegate:translate(locale, 'unknown', nil, 'literal'), 'literal', 'explicit fallback')
    F.raises(function () delegate:translate(locale, 'a') end, 'argument', 'missing argument')
    local report = delegate:inspect('fr')
    F.eq(table.concat(report.invalid, ','), 'b,c,retired', 'invalid names, braces and retired keys')
    F.eq(delegate:translate(locale, 'retired', nil, '-'), '-', 'removed messages stay inactive')
    F.eq(table.concat(report.covered, ','), 'a', 'one direct override')
    F.eq(table.concat(report.missing, ','), 'd', 'missing excludes invalid')
    report.covered[1] = 'changed'
    F.eq(delegate:inspect('fr').covered[1], 'a', 'report copy')
    F.eq(delegate:inspect('fr-CA').exists, false, 'no direct regional overrides')
    F.raises(function ()
        Delegate({ domain = 'sample', locales = { en = { a = '{n}' }, fr = { a = '{x}' } } })
    end, 'incompatible', 'bundled parameter mismatch')
end)

F.test('partial domains use the built-in translator only for missing keys', function ()
    local scope = Localizations({
        locale = Locale('fr'),
        delegates = {
            Delegate({ domain = 'material', locales = { en = { save = 'Store' }, fr = { save = 'Enregistrer' } } })
        },
        child = widgets.SizedBox.shrink()
    })
    local calls = 0
    local english = Actions.translator(nil)
    local function otherwise(key, args)
        calls = calls + 1
        return english(key, args)
    end
    local tr = scope:translator('material', otherwise)
    F.eq(tr('save'), 'Enregistrer', 'translated action wins')
    F.eq(tr('cancel', nil, 'Back'), 'Back', 'caller literal wins over secondary translator')
    F.eq(calls, 0, 'no eager fallback rendering')
    F.eq(tr('settings.unsaved', { count = 2 }), 'Unsaved changes: 2', 'render missing message on demand')
    F.eq(calls, 1, 'only a miss invokes the fallback')
    F.eq(scope:translate('material', 'cancel'), 'cancel', 'raw domain stays independent')
    F.eq(scope:translator('absent', english)('cancel'), 'Cancel', 'no domain uses the default')
    F.eq(scope:translator('absent', otherwise)('cancel', nil, 'Back'), 'Back', 'literal wins without a domain')
    F.eq(calls, 1, 'missing domain does not force eager fallback')
end)

F.test('language changes rebuild dependent text and preserve separate roots and nested scopes', function ()
    local delegate = Actions.delegate({ ['zh-Hans'] = { save = '存储' } })
    ---@class LocalizationProbe: elxosc.StatelessWidget
    ---@overload fun(): self
    local Probe = std.class.new('LocalizationProbe', widgets.StatelessWidget)
    local builds, results, translators = {}, {}, {}
    function Probe:build(context)
        local scope = Localizations.of(context)
        builds[self] = (builds[self] or 0) + 1
        local tr = Actions.translator(context)
        local value = Actions.of(context).save
        F.eq(tr, Actions.of(context).translate, 'typed view shares the bound translator')
        F.eq(tr('save'), value, 'direct translator agrees with typed view')
        F.eq(scope:translator('absent')('save', nil, 'literal'), 'literal', 'missing domain')
        translators[self] = tr
        F.eq(value, scope:translate('material', 'save'), 'typed lookup agrees')
        results[self] = value
        return widgets.SizedBox({ width = #value, height = 10 })
    end
    local first, inner, other = Probe(), Probe(), Probe()
    local function wrap(tag, child)
        return Localizations({ locale = Locale(tag), delegates = { delegate }, child = child })
    end
    local function attach(widget)
        local owner = render_owner.RenderOwner()
        owner:set_viewport(constraints.Constraints.tight(200, 100))
        local tree = widgets.WidgetsBinding.ensure_initialized():attach(widget, owner)
        owner:layout()
        return tree, owner
    end
    local nested = wrap('en', first):override(Locale('en'), inner)
    local child = widgets.Column({ children = { first, nested } })
    local tree, owner = attach(wrap('en', child))
    local other_tree, other_owner = attach(wrap('en', other))
    tree:set_root_widget(wrap('EN', child))
    tree:flush_build()
    F.eq(builds[first], 1, 'equal environment skips rebuild')
    local original = translators[first]
    tree:set_root_widget(wrap('zh-CN', child))
    tree:flush_build()
    owner:layout()
    F.eq(results[first], '存储', 'new language with custom override')
    F.eq(original('save'), 'Save', 'earlier callback retains its language')
    local before_replacement = translators[first]
    F.eq(builds[first], 2, 'dependent updated once')
    F.eq(builds[inner], 1, 'nested locale isolated')
    F.eq(builds[other], 1, 'independent root isolated')
    delegate = Actions.delegate()
    tree:set_root_widget(wrap('zh-CN', child))
    tree:flush_build()
    owner:layout()
    F.eq(results[first], '保存', 'replacement delegate refreshes the same locale')
    F.eq(before_replacement('save'), '存储', 'old translator keeps its delegate')
    F.eq(builds[inner], 1, 'nested scope keeps its original delegate')
    tree:dispose()
    owner:dispose()
    other_tree:dispose()
    other_owner:dispose()
end)
