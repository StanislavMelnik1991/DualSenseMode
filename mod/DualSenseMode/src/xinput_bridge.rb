# encoding: utf-8
#==============================================================================
# Преобразование состояния DualSense в XInput-совместимое состояние для
# WolfPad.get_state (массив как у String#unpack("LSCCssss")):
#   [packet, buttons(16 бит), left_trigger(0..255), right_trigger(0..255),
#    thumbLX, thumbLY, thumbRX, thumbRY]  (стики -32768..32767)
#==============================================================================
module DualSenseMode
  class XInputBridge
    # XInput wButtons
    DPAD_UP    = 0x0001
    DPAD_DOWN  = 0x0002
    DPAD_LEFT  = 0x0004
    DPAD_RIGHT = 0x0008
    START      = 0x0010
    BACK       = 0x0020
    LEFT_THUMB = 0x0040
    RIGHT_THUMB = 0x0080
    LB         = 0x0100
    RB         = 0x0200
    A          = 0x1000
    B          = 0x2000
    X          = 0x4000
    Y          = 0x8000

    TARGETS = {
      "none"  => nil,
      "back"  => BACK,
      "start" => START,
      "a"     => A,
      "b"     => B,
      "x"     => X,
      "y"     => Y,
      "lb"    => LB,
      "rb"    => RB,
      "l3"    => LEFT_THUMB,
      "r3"    => RIGHT_THUMB,
      "lt"    => :lt,
      "rt"    => :rt
    } unless const_defined?(:TARGETS)

    def initialize(config)
      @config = config
      @packet = 0
    end

    def build(rep, tp_click_to_mouse = false)
      @packet = (@packet + 1) & 0x0FFFFFFF

      btn = 0
      hat = rep.hat
      btn |= DPAD_UP    if hat == 0 || hat == 1 || hat == 7
      btn |= DPAD_DOWN  if hat == 3 || hat == 4 || hat == 5
      btn |= DPAD_LEFT  if hat == 5 || hat == 6 || hat == 7
      btn |= DPAD_RIGHT if hat == 1 || hat == 2 || hat == 3

      face = rep.face
      cross  = (face & 0x02) != 0
      circle = (face & 0x04) != 0
      if @config.swap_face?
        cross, circle = circle, cross
      end
      btn |= A if cross          # ✕ Cross   -> A (подтвердить/взаимодействие)
      btn |= B if circle         # ○ Circle  -> B (отмена)
      btn |= X if (face & 0x01) != 0   # □ Square   -> X
      btn |= Y if (face & 0x08) != 0   # △ Triangle -> Y

      b1 = rep.b1
      btn |= LB          if (b1 & 0x01) != 0   # L1      -> LB
      btn |= RB          if (b1 & 0x02) != 0   # R1      -> RB
      btn |= BACK        if (b1 & 0x10) != 0   # Create  -> Back
      btn |= START       if (b1 & 0x20) != 0   # Options -> Start
      btn |= LEFT_THUMB  if (b1 & 0x40) != 0   # L3
      btn |= RIGHT_THUMB if (b1 & 0x80) != 0   # R3

      th = (@config.trigger_threshold * 255.0).to_i
      l2 = rep.l2.to_i
      r2 = rep.r2.to_i
      l2 = 255 if l2 < 255 && (b1 & 0x04) != 0 && l2 < th
      r2 = 255 if r2 < 255 && (b1 & 0x08) != 0 && r2 < th

      ps = (rep.b2 & 0x01) != 0
      tp = (rep.b2 & 0x02) != 0
      btn, l2, r2 = apply_target(@config.ps_as, ps, btn, l2, r2)
      unless tp_click_to_mouse
        btn, l2, r2 = apply_target(@config.touchpad_as, tp, btn, l2, r2)
      end

      lx = clamp16((rep.lx.to_i - 128) * 256)
      ly = clamp16((128 - rep.ly.to_i) * 256)   # в XInput вверх = +
      rx = clamp16((rep.rx.to_i - 128) * 256)
      ry = clamp16((128 - rep.ry.to_i) * 256)

      [@packet, btn & 0xFFFF, l2 & 0xFF, r2 & 0xFF, lx, ly, rx, ry]
    end

    private

    def apply_target(target, pressed, btn, l2, r2)
      return [btn, l2, r2] unless pressed
      t = TARGETS[target]
      return [btn, l2, r2] if t.nil?
      if t == :lt
        l2 = 255
      elsif t == :rt
        r2 = 255
      else
        btn |= t
      end
      [btn, l2, r2]
    end

    def clamp16(v)
      return -32768 if v < -32768
      return 32767 if v > 32767
      v
    end
  end
end
