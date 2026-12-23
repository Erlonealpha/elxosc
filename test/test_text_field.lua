-- Tests for KeyEvent.text, single FocusNode/FocusManager, Material TextField,
-- host elxosc-text-input section lifecycle, and config string/unbounded-number editors.

---@diagnostic disable: undefined-field, need-check-nil, inject-field, generic-constraint-mismatch, call-non-callable
---@using elxosc
local F = require 'framework'
local mp_stub = require 'mp_stub'
mp_stub.install()

local std = require 'elxlibs.std'
local widgets = require 'widgets'
local material = require 'material'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local key_event_mod = require 'src.foundation.key_event'
local frame_clock_mod = require 'src.scheduler.frame_clock'
local scheduler_mod = require 'src.scheduler.scheduler'
local render_owner_mod = require 'src.render.render_owner'
local binding_mod = require 'src.widgets.widgets_binding'
local record_canvas = require 'src.backends.record'
local text_layout = require 'src.text.text_layout'
local ass_text_layout = require 'src.backends.ass_text_layout'
local focus_mod = require 'src.widgets.focus'
local editable_text_mod = require 'src.widgets.editable_text'
local text_field_mod = require 'src.material.text_field'
local theme_mod = require 'src.material.theme'
local mpv_app_mod = require 'host.mpv_app'
local config_mod = require 'config'
local config_settings_mod = require 'config.src.settings'

local Offset = geometry.Offset
local Rect = geometry.Rect
local Constraints = constraints_mod.Constraints
local KeyEvent = key_event_mod.KeyEvent
local FrameClock = frame_clock_mod.FrameClock
local Scheduler = scheduler_mod.Scheduler
local RenderOwner = render_owner_mod.RenderOwner
local WidgetsBinding = binding_mod.WidgetsBinding
local RecordCanvas = record_canvas.RecordCanvas
local WidgetsApp = widgets.WidgetsApp
local DisplaySnapshot = widgets.DisplaySnapshot
local Stack = widgets.Stack
local Positioned = widgets.Positioned
local Container = widgets.Container
local FocusNode = focus_mod.FocusNode
local FocusManager = focus_mod.FocusManager
local FocusScope = focus_mod.FocusScope
local TextField = text_field_mod.TextField
local TextEditingController = text_field_mod.TextEditingController
local TextFieldThemeData = theme_mod.TextFieldThemeData
local HostApp = mpv_app_mod.App
local fake = mp_stub.fake

text_layout.set_default(ass_text_layout.AssTextLayout())

---@class test.TextFieldClock: FrameClock
---@field time    number
---@field pending boolean
---@overload fun(): self
local ManualClock = std.class.new('test.TextFieldClock', FrameClock)
function ManualClock:__init()
    self.time = 0
    self.pending = false
end
function ManualClock:now()
    return self.time
end
function ManualClock:request_frame()
    self.pending = true
end
function ManualClock:tick(dt)
    self.time = self.time + dt
    if self.pending then
        self.pending = false
        self:_emit()
    end
end

local function mount(root_widget, width, height)
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local owner = RenderOwner()
    owner:set_viewport(Constraints.tight(width or 800, height or 600))
    local binding = WidgetsBinding.ensure_initialized():attach(root_widget, owner, scheduler)
    local canvas = RecordCanvas()
    local function pump(dt)
        if dt and dt > 0 then
            clock:tick(dt)
        end
        binding:flush_build()
        owner:layout()
        owner:paint(canvas)
    end
    pump(0)
    return { clock = clock, scheduler = scheduler, owner = owner, binding = binding, canvas = canvas, pump = pump }
end

local function find_element(root, predicate)
    if not root then
        return nil
    end
    if predicate(root) then
        return root
    end
    for _, child in ipairs(root:element_children()) do
        local found = find_element(child, predicate)
        if found then
            return found
        end
    end
    return nil
end

local function find_by_key(root, key)
    return find_element(root, function (el)
        return el.widget and el.widget.key == key
    end)
end

local function rect_for_key(env, key)
    local el = find_by_key(env.binding.root_element, key)
    if not el then
        return nil
    end
    local ro = el:first_render_object()
    if not ro then
        return nil
    end
    local t = ro:paint_transform_to(env.owner.root)
    return Rect.from_ltwh(t.tx, t.ty, ro.size.width * t.a, ro.size.height * t.d)
end

local function center_of(rect)
    return Offset((rect.left + rect.right) * 0.5, (rect.top + rect.bottom) * 0.5)
end

F.section('CE-2: collector identity, KeyEvent.text and FocusManager')

F.test('collector exports preserve direct-source identity', function ()
    F.eq(widgets.FocusNode, FocusNode, 'widgets.FocusNode identity')
    F.eq(widgets.FocusManager, FocusManager, 'widgets.FocusManager identity')
    F.eq(widgets.FocusScope, FocusScope, 'widgets.FocusScope identity')
    F.eq(widgets.EditableText, editable_text_mod.EditableText, 'widgets.EditableText identity')
    F.eq(
        widgets.TextEditingController, editable_text_mod.TextEditingController, 'widgets.TextEditingController identity'
    )
    F.eq(material.TextField, TextField, 'material.TextField identity')
    F.eq(material.TextEditingController, TextEditingController, 'material.TextEditingController identity')
    F.eq(
        material.TextEditingController, editable_text_mod.TextEditingController,
        'material and widgets share TextEditingController identity'
    )
    F.eq(material.TextFieldThemeData, TextFieldThemeData, 'material.TextFieldThemeData identity')
end)

F.test('KeyEvent accepts optional text field and rejects non-string text', function ()
    local ev = KeyEvent({ key = 'a', type = 'press', text = 'a' })
    F.eq(ev.text, 'a', 'text preserved')
    local ev_nil = KeyEvent({ key = 'ESC', type = 'press' })
    F.eq(ev_nil.text, nil, 'nil text allowed')
    ---@type any
    local bad_text = 123
    F.raises(function ()
        KeyEvent({ key = 'a', type = 'press', text = bad_text })
    end, 'KeyEvent.text', 'non-string text rejected')
end)

F.test('FocusManager enforces single primary focus and dispose auto-unfocuses', function ()
    local manager = FocusManager()
    local a = FocusNode({ wants_text_input = true })
    local b = FocusNode({ wants_text_input = false })
    manager:request_focus(a)
    F.eq(a:has_focus(), true, 'a gains focus')
    F.eq(manager:wants_text_input(), true, 'wants_text_input reflects primary node')
    manager:request_focus(b)
    F.eq(a:has_focus(), false, 'a loses focus when b gains focus')
    F.eq(b:has_focus(), true, 'b gains focus')
    F.eq(manager:wants_text_input(), false, 'wants_text_input updates to false')
    b:dispose()
    F.eq(manager:has_focus(), false, 'disposing primary node clears focus')
end)

F.section('CE-2: TextField editing, focus lifecycle and zero-idle')

F.test('TextField handles click focus, editing keys, Ctrl+A, submit, ESC revert and click-outside blur', function ()
    local submitted = nil
    local completed = nil
    local ctrl = TextEditingController('abc')
    local env = mount(WidgetsApp({
            display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
            child = Stack({
                children = {
                    Container({ key = 'outside-bg', width = 800, height = 600 }),
                    Positioned({
                        left = 100,
                        top = 100,
                        width = 180,
                        height = 30,
                        child = TextField({
                            key = 'tf-main',
                            value = 'abc',
                            controller = ctrl,
                            width = 180,
                            height = 30,
                            on_submitted = function (val)
                                submitted = val
                            end,
                            on_editing_complete = function (val)
                                completed = val
                            end
                        })
                    })
                }
            })
        }), 800, 600)

    local tf_el = find_by_key(env.binding.root_element, 'tf-main')
    local function find_editable_state(root_el)
        if root_el == nil then
            return nil
        end
        if root_el.state ~= nil and type(root_el.state.handle_key) == 'function' then
            return root_el.state
        end
        if root_el.child ~= nil then
            local found = find_editable_state(root_el.child)
            if found ~= nil then
                return found
            end
        end
        if root_el.children ~= nil then
            for _, child in ipairs(root_el.children) do
                local found = find_editable_state(child)
                if found ~= nil then
                    return found
                end
            end
        end
        return nil
    end
    local tf_rect = rect_for_key(env, 'tf-main')
    F.eq(tf_el.state:wants_text_input(), false, 'unfocused TextField does not claim text input')

    -- Click inside TextField -> focuses
    local p = center_of(tf_rect)
    env.owner:dispatch_pointer('down', p, 'left')
    env.owner:dispatch_pointer('up', p, 'left')
    env.pump(0)
    F.eq(tf_el.state.focused, true, 'click focuses TextField')
    F.eq(tf_el.state:wants_text_input(), true, 'focused TextField claims text input')
    F.eq(env.scheduler:is_frame_scheduled(), true, 'focused TextField runs cursor blink animation')
    local edit_state = find_editable_state(tf_el)
    F.ok(edit_state ~= nil, 'TextField delegates editing to EditableTextState')

    -- Move to end, insert text, backspace, home, delete, Ctrl+A replace
    edit_state:handle_key(KeyEvent({ key = 'END', type = 'press' }))
    edit_state:handle_key(KeyEvent({ key = 'd', type = 'press', text = 'd' }))
    edit_state:handle_key(KeyEvent({ key = 'SPACE', type = 'press', text = ' ' }))
    edit_state:handle_key(KeyEvent({ key = 'x', type = 'press', text = 'x' }))
    F.eq(ctrl.text, 'abcd x', 'typing inserts at cursor')
    edit_state:handle_key(KeyEvent({ key = 'BS', type = 'press' }))
    F.eq(ctrl.text, 'abcd ', 'backspace removes char before cursor')
    edit_state:handle_key(KeyEvent({ key = 'HOME', type = 'press' }))
    edit_state:handle_key(KeyEvent({ key = 'DEL', type = 'press' }))
    F.eq(ctrl.text, 'bcd ', 'home + delete removes first char')
    edit_state:handle_key(KeyEvent({ key = 'a', type = 'press', modifiers = { ctrl = true } }))
    F.eq(ctrl.selected_all, true, 'Ctrl+A selects all')
    edit_state:handle_key(KeyEvent({ key = 'z', type = 'press', text = 'z' }))
    F.eq(ctrl.text, 'z', 'typing after Ctrl+A replaces selection')

    -- ESC reverts to value and unfocuses without calling on_editing_complete
    F.eq(edit_state:handle_key(KeyEvent({ key = 'ESC', type = 'press' })), true, 'ESC consumed by TextField')
    env.pump(0.016)
    F.eq(tf_el.state.focused, false, 'ESC blurs TextField')
    F.eq(ctrl.text, 'abc', 'ESC reverts draft to value')
    F.eq(env.scheduler:is_frame_scheduled(), false, 'zero-idle after blur stops cursor blink')
    F.eq(completed, nil, 'ESC revert skips on_editing_complete')

    -- Refocus, type, press ENTER -> submits and blurs
    env.owner:dispatch_pointer('down', p, 'left')
    env.owner:dispatch_pointer('up', p, 'left')
    env.pump(0)
    local focused_canvas = RecordCanvas()
    env.owner.root:mark_needs_paint()
    env.owner:paint(focused_canvas)
    F.ok(focused_canvas:count('draw_rrect') >= 2, 'TextField paints fill and border')
    F.ok(focused_canvas:count('draw_text') >= 1, 'TextField paints text')
    F.ok(focused_canvas:count('draw_line') >= 1, 'focused TextField paints caret line')
    local caret_op = nil
    for _, op in ipairs(focused_canvas.ops) do
        if op.name == 'draw_line' then
            caret_op = op
            break
        end
    end
    local caret_paint = caret_op ~= nil and caret_op[3] or nil
    F.ok(
        caret_paint ~= nil and caret_paint.color.a > 0.9, 'focused TextField caret paints with visible alpha (not /255)'
    )
    edit_state = find_editable_state(tf_el)
    edit_state:handle_key(KeyEvent({ key = 'END', type = 'press' }))
    edit_state:handle_key(KeyEvent({ key = '1', type = 'press', text = '1' }))
    edit_state:handle_key(KeyEvent({ key = 'ENTER', type = 'press' }))
    env.pump(0)
    F.eq(submitted, 'abc1', 'ENTER triggers on_submitted')
    F.eq(tf_el.state.focused, false, 'ENTER blurs TextField')

    -- Refocus, edit, click outside -> blurs and calls on_editing_complete
    env.owner:dispatch_pointer('down', p, 'left')
    env.owner:dispatch_pointer('up', p, 'left')
    env.pump(0)
    edit_state = find_editable_state(tf_el)
    edit_state:handle_key(KeyEvent({ key = 'END', type = 'press' }))
    edit_state:handle_key(KeyEvent({ key = '2', type = 'press', text = '2' }))
    env.owner:dispatch_pointer('down', Offset(10, 10), 'left')
    env.owner:dispatch_pointer('up', Offset(10, 10), 'left')
    env.pump(0)
    F.eq(tf_el.state.focused, false, 'click outside blurs TextField')
    F.eq(completed, 'abc12', 'blur calls on_editing_complete')
    env.binding:dispose()
end)

F.section('CE-2: host TEXT_INPUT_SECTION and config settings editors')

F.test('host MpInput toggles elxosc-text-input across focus, blur and shutdown', function ()
    mp_stub.reset()
    local ctrl = TextEditingController('hi')
    local app = HostApp(Stack({
            children = {
                Container({ width = 1280, height = 720 }),
                Positioned({
                    left = 100,
                    top = 100,
                    width = 180,
                    height = 30,
                    child = TextField({ key = 'host-tf', controller = ctrl, width = 180, height = 30 })
                })
            }
        }))
    app:render()
    F.eq(fake.bindings_enabled_sections['elxosc-text-input'], nil, 'text input section disabled initially')

    -- Click TextField to focus
    app.owner:dispatch_pointer('down', Offset(150, 115), 'left')
    app.owner:dispatch_pointer('up', Offset(150, 115), 'left')
    app:render()
    F.ok(fake.bindings_enabled_sections['elxosc-text-input'] ~= nil, 'text input section enabled when focused')

    -- Fire bound key '!' and 'a' from elxosc-text-input section
    local text_bindings = fake.binding_sections['elxosc-text-input'].list
    local function press_bound(name)
        for _, entry in ipairs(text_bindings) do
            if entry[1] == name then
                F.eq(entry[3], nil, name .. ' uses 2-tuple binding (no separate down override)')
                F.eq(entry[4], nil, name .. ' must not bind slot-4 key-up handler (prevents double-fire)')
                entry[2]()
                app:render()
                return true
            end
        end
        return false
    end
    F.ok(press_bound('END'), 'END binding present')
    F.ok(press_bound('!'), 'punctuation binding present')
    F.ok(press_bound('SHARP'), 'SHARP (#) binding present')
    F.ok(press_bound('KP7'), 'KP7 numpad binding present')
    F.ok(press_bound('KP_DEC'), 'KP_DEC numpad binding present')
    F.eq(ctrl.text, 'hi!#7.', 'host text input section routes typed and numpad characters once')

    -- ESC blurs and immediately disables elxosc-text-input
    F.ok(press_bound('ESC'), 'ESC binding present')
    F.eq(fake.bindings_enabled_sections['elxosc-text-input'], nil, 'text input section disabled after ESC blur')

    -- Refocus then shutdown -> must disable section
    app.owner:dispatch_pointer('down', Offset(150, 115), 'left')
    app.owner:dispatch_pointer('up', Offset(150, 115), 'left')
    app:render()
    F.ok(fake.bindings_enabled_sections['elxosc-text-input'] ~= nil, 're-enabled on refocus')
    app:shutdown()
    F.eq(fake.bindings_enabled_sections['elxosc-text-input'], nil, 'disabled on shutdown')
end)

F.test('config settings uses TextField for writable string and unbounded number items with validation', function ()
    local registry = config_mod.ConfigRegistry()
    registry:register({
        key = 'ext.test.label',
        type = 'string',
        default = 'hello',
        access = 'public'
    })
    registry:register({
        key = 'ext.test.unbounded_num',
        type = 'number',
        default = 10,
        step = 0.5,
        access = 'public'
    })
    local store = config_mod.ConfigStore({ registry = registry })

    local Locale = require('src.foundation.locale').Locale
    local delegate = material.MaterialLocalizations.delegate()
    local app = WidgetsApp({
        display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
        child = config_settings_mod.build_settings_sections(store, { prefix = 'ext.test' })
    })
    local function localized(tag)
        return widgets.Localizations({ locale = Locale(tag), delegates = { delegate }, child = app })
    end
    local env = mount(localized('en'), 800, 600)

    local str_tf = find_by_key(env.binding.root_element, 'cfg-ctrl-ext.test.label')
    local num_tf = find_by_key(env.binding.root_element, 'cfg-ctrl-ext.test.unbounded_num')
    F.ok(str_tf ~= nil and str_tf.widget.__class == TextField, 'writable string renders TextField')
    F.ok(num_tf ~= nil and num_tf.widget.__class == TextField, 'unbounded number renders TextField')
    F.ok(find_by_key(env.binding.root_element, 'cfg-dec-ext.test.unbounded_num') ~= nil, 'stepper dec retained')
    F.ok(find_by_key(env.binding.root_element, 'cfg-inc-ext.test.unbounded_num') ~= nil, 'stepper inc retained')

    -- Edit string config via TextField submit
    local function find_editable_in(root_el)
        if root_el == nil then
            return nil
        end
        if root_el.state ~= nil and type(root_el.state.handle_key) == 'function' then
            return root_el.state
        end
        if root_el.child ~= nil then
            local found = find_editable_in(root_el.child)
            if found ~= nil then
                return found
            end
        end
        if root_el.children ~= nil then
            for _, child in ipairs(root_el.children) do
                local found = find_editable_in(child)
                if found ~= nil then
                    return found
                end
            end
        end
        return nil
    end
    str_tf.state.focus_node:request_focus()
    env.pump(0)
    local str_edit = find_editable_in(str_tf)
    str_edit:handle_key(KeyEvent({ key = 'a', type = 'press', modifiers = { ctrl = true } }))
    str_edit:handle_key(KeyEvent({ key = 'w', type = 'press', text = 'world' }))
    str_edit:handle_key(KeyEvent({ key = 'ENTER', type = 'press' }))
    env.pump(0)
    F.eq(store:get('ext.test.label'), 'world', 'string TextField commits to ConfigStore')

    -- Edit unbounded number with invalid text -> error shown, stored value untouched
    num_tf = find_by_key(env.binding.root_element, 'cfg-ctrl-ext.test.unbounded_num')
    num_tf.state.focus_node:request_focus()
    env.pump(0)
    local num_edit = find_editable_in(num_tf)
    num_edit:handle_key(KeyEvent({ key = 'a', type = 'press', modifiers = { ctrl = true } }))
    num_edit:handle_key(KeyEvent({ key = 'x', type = 'press', text = 'abc' }))
    num_edit:handle_key(KeyEvent({ key = 'ENTER', type = 'press' }))
    env.pump(0)
    F.eq(store:get('ext.test.unbounded_num'), 10, 'invalid numeric input does not overwrite store')
    num_tf = find_by_key(env.binding.root_element, 'cfg-ctrl-ext.test.unbounded_num')
    F.eq(num_tf.widget.error_text, 'Enter a valid number', 'input error in English')
    local editing_state = num_tf.state
    local focus = editing_state.focus_node
    focus:request_focus()
    env.pump(0)
    env.binding:set_root_widget(localized('zh-Hans'))
    env.pump(0)
    num_tf = find_by_key(env.binding.root_element, 'cfg-ctrl-ext.test.unbounded_num')
    F.eq(num_tf.state, editing_state, 'editor survives locale change')
    F.eq(num_tf.state.focus_node, focus, 'focus node retained')
    F.eq(num_tf.widget.error_text, '请输入有效数字', 'existing error relabeled')

    -- Edit unbounded number with valid value -> quantized and saved
    num_tf.state.focus_node:request_focus()
    env.pump(0)
    num_edit = find_editable_in(num_tf)
    num_edit:handle_key(KeyEvent({ key = 'a', type = 'press', modifiers = { ctrl = true } }))
    num_edit:handle_key(KeyEvent({ key = '2', type = 'press', text = '12.6' }))
    num_edit:handle_key(KeyEvent({ key = 'ENTER', type = 'press' }))
    env.pump(0)
    local stored_num = store:get('ext.test.unbounded_num') --[[@as number]]
    F.eq(
        find_by_key(env.binding.root_element, 'cfg-ctrl-ext.test.unbounded_num').widget.error_text, nil,
        'successful edit clears error'
    )
    F.close(stored_num, 12.5, 'valid numeric input quantized to step 0.5 and stored')
    env.binding:dispose()
end)

F.test('TextField with prefix/suffix fits narrow width, scrolls long text and positions clicks accurately', function ()
    local ctrl = TextEditingController('abcdefghijklmnop')
    local Host = std.class.new('AffixTextFieldHost', widgets.StatefulWidget)
    local HostState = std.class.new('AffixTextFieldHostState', widgets.State)
    local host_ref = nil
    function HostState:init_state()
        self.show_affix = true
        host_ref = self
    end
    function HostState:build()
        return widgets.Align(TextField({
                key = 'affix-tf',
                controller = ctrl,
                width = 120,
                height = 30,
                prefix = self.show_affix and Container({ key = 'tf-prefix', width = 28, height = 24 }) or nil,
                suffix = self.show_affix and Container({ key = 'tf-suffix', width = 24, height = 24 }) or nil
            }), { alignment = Offset(0, 0) })
    end
    function Host:create_state()
        return HostState()
    end

    local env = mount(Host(), 400, 200)
    local tf_el = find_by_key(env.binding.root_element, 'affix-tf')
    local tf_ro = tf_el:first_render_object()
    F.close(tf_ro.size.width, 120, 'TextField with prefix/suffix does not overflow declared width', 0.5)

    local edit_el = nil
    local function find_editable_el(el)
        if el == nil then
            return nil
        end
        if std.isinstance(el.widget, widgets.EditableText) then
            return el
        end
        if el.child ~= nil then
            local found = find_editable_el(el.child)
            if found ~= nil then
                return found
            end
        end
        if el.children ~= nil then
            for _, child in ipairs(el.children) do
                local found = find_editable_el(child)
                if found ~= nil then
                    return found
                end
            end
        end
        return nil
    end
    edit_el = find_editable_el(tf_el)
    F.ok(edit_el ~= nil, 'EditableText mounted inside prefix/suffix Row')
    local edit_ro = edit_el:first_render_object()
    F.ok(
        edit_ro.size.width > 50 and edit_ro.size.width <= 70,
        'EditableText gets remaining width (120 - border - 28 - 24)'
    )

    -- Click inside the EditableText area (after 28px prefix + border) and verify cursor & scroll
    local click_point = Offset(38, 15)
    env.owner:dispatch_pointer('down', click_point, 'left')
    env.owner:dispatch_pointer('up', click_point, 'left')
    env.pump(0)
    F.eq(tf_el.state.focused, true, 'clicking EditableText beside prefix focuses TextField')
    F.ok(ctrl.cursor < #ctrl.text, 'clicking near left of EditableText moves cursor from end')

    -- Move cursor to end of long text and paint -> horizontal scroll activates for narrow inner width
    edit_el.state:handle_key(KeyEvent({ key = 'END', type = 'press' }))
    env.pump(0)
    local canvas = RecordCanvas()
    env.owner.root:mark_needs_paint()
    env.owner:paint(canvas)
    F.ok(edit_el.state._scroll_x > 0, 'long text scrolls horizontally inside narrow prefix/suffix EditableText')

    -- Dynamically remove prefix/suffix -> EditableText expands back to full inner width
    host_ref:set_state(function () host_ref.show_affix = false end)
    env.pump(0)
    edit_el = find_editable_el(find_by_key(env.binding.root_element, 'affix-tf'))
    F.ok(edit_el:first_render_object().size.width > 110, 'removing prefix/suffix restores full inner width')
    env.binding:dispose()
end)
