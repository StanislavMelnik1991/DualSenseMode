# encoding: utf-8
#==============================================================================
# «Тачпад как мышь» (config: touchpad_mouse = on).
#
# Работает только когда в игре включён режим мыши (MouseEnable -> Mouse.usable?):
# игра сама читает системный курсор (4000_Mouse_Support.rb) и использует его для
# наведения в меню и для направления движения/прицеливания (Mouse.GetDirection).
#
# Логика:
#   - палец на тачпаде: абсолютные координаты 0..1920 x 0..1079 -> относительное
#     смещение курсора (mouse_event MOUSEEVENTF_MOVE), масштаб = ширина экрана / 1920
#     * touchpad_sensitivity;
#   - нажатие тачпада (клик) -> ЛКМ (down/up) вместо маппинга touchpad_as.
#==============================================================================
module DualSenseMode
  class TouchpadMouse
    TOUCHPAD_W = 1920.0 unless const_defined?(:TOUCHPAD_W)
    TOUCHPAD_H = 1080.0 unless const_defined?(:TOUCHPAD_H)

    def initialize(config)
      @config = config
      @emitter = MouseEmitter.new
      @was_down = false
      @last_x = 0
      @last_y = 0
      @acc_x = 0.0
      @acc_y = 0.0
      @click_sent_down = false
      @warned_mouse_off = false
    end

    # Режим включён и игра сейчас в режиме мыши?
    def active?
      return false unless @config.touchpad_mouse?
      return false unless @emitter.available?
      if defined?(Mouse) && Mouse.respond_to?(:usable?)
        ok = Mouse.usable?
        if !ok && !@warned_mouse_off
          @warned_mouse_off = true
          Log.info("touchpad_mouse: waiting for in-game mouse mode (MouseEnable = ON)")
        end
        return ok
      end
      true
    end

    def reset
      @was_down = false
      @acc_x = 0.0
      @acc_y = 0.0
      if @click_sent_down
        @emitter.left_up
        @click_sent_down = false
      end
    end

    # rep — DualSenseMode::Report; click — нажатие тачпада (b2 & 0x02)
    def process(rep, click)
      x, y, down = primary_point(rep)
      if down != @was_down
        Log.debug("touchpad #{down ? 'down' : 'up'} at #{x},#{y}")
      end
      if down
        if @was_down
          dx = x - @last_x
          dy = y - @last_y
          sx = @emitter.screen_width.to_f / TOUCHPAD_W * @config.touchpad_sensitivity
          sy = @emitter.screen_height.to_f / TOUCHPAD_H * @config.touchpad_sensitivity
          @acc_x += dx * sx
          @acc_y += dy * sy
          mx = @acc_x.to_i
          my = @acc_y.to_i
          if mx != 0 || my != 0
            @emitter.move(mx, my)
            @acc_x -= mx
            @acc_y -= my
          end
        end
        @last_x = x
        @last_y = y
        @was_down = true
      else
        @was_down = false
        @acc_x = 0.0
        @acc_y = 0.0
      end

      if click
        unless @click_sent_down
          @emitter.left_down
          @click_sent_down = true
        end
      elsif @click_sent_down
        @emitter.left_up
        @click_sent_down = false
      end
    end

    private

    # Возвращает [x, y, down?] по первому нажатому касанию (tp1, иначе tp2)
    def primary_point(rep)
      return [rep.tp1_x, rep.tp1_y, true] if rep.tp1_down
      return [rep.tp2_x, rep.tp2_y, true] if rep.tp2_down
      [0, 0, false]
    end
  end
end
