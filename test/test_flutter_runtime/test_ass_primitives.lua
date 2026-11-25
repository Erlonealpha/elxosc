-- Exact direct primitive lowering against the independently retained Path encoder.
local F = require 'framework'
local geometry = require 'src.foundation.geometry'
local Color = require('src.foundation.color').Color
local Paint = require('src.painting.paint').Paint
local Path = require('src.painting.path').Path
local AssCanvas = require('src.backends.ass_canvas').AssCanvas
local Rect = geometry.Rect

F.section('ASS: direct primitive equivalence')

for _, subpixel in ipairs({ 1, 4, 8 }) do
    F.test('rect/rrect exact Path output at subpixel ' .. subpixel, function ()
        for _, bounds in ipairs({
            { 0, 0, 20, 10 },
            { -3.0625, -7.5, 21.125, 30.25 },
            { 2, 2, 2, 2 },
            { 4, 8, -4, -8 },
            { -10000, -10000, 20000, 20000 }
        }) do
            local rect = Rect(unpack(bounds))
            for _, radius in ipairs({ -2, 0, 0.125, 3, 100000 }) do
                for _, style in ipairs({ 'fill', 'stroke' }) do
                    local actual, expected = AssCanvas(subpixel), AssCanvas(subpixel)
                    local paint = Paint(Color(0.25, 0.5, 0.75, 0.3), style, 1.5)
                    paint.blur_radius = 2
                    for _, canvas in ipairs({ actual, expected }) do
                        canvas:save()
                        canvas:translate(-0.5, 8.125)
                        canvas:scale(1.25, 1.75)
                        canvas:opacity(0.6)
                        canvas:clip_rect(Rect(-50, -50, 100, 100))
                    end
                    actual:draw_rect(rect, paint)
                    expected:draw_path(Path():add_rect(rect), paint)
                    actual:draw_rrect(rect, radius, paint)
                    expected:draw_path(Path():add_rrect(rect, radius), paint)
                    F.eq(actual:text(), expected:text(), 'byte-exact primitive lowering')
                end
            end
        end
    end)
end

F.test('default paint and overridden path encoder preserve their behavior', function ()
    local actual, expected = AssCanvas(), AssCanvas()
    actual:draw_rect(Rect(0, 0, 4, 5), nil)
    expected:draw_path(Path():add_rect(Rect(0, 0, 4, 5)), nil)
    F.eq(actual:text(), expected:text(), 'default paint remains black')
    local calls = 0
    local original = actual._emit_path
    ---@param self elxosc.AssCanvas
    actual._emit_path = function (self, ...)
        calls = calls + 1
        return original(self, ...)
    end
    actual:draw_rect(Rect(0, 0, 4, 5), nil)
    actual:draw_rrect(Rect(0, 0, 4, 5), 2, nil)
    F.eq(calls, 2, 'custom lowering override retained')
end)
