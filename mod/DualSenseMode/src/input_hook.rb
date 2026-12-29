# encoding: utf-8
#==============================================================================
# Шим WolfPad.get_state: игра получает состояние DualSense в XInput-виде.
# WolfPad (Data/Scripts/Frames/RVscript/2000_GamePad.rb) дальше сам считает
# @holds/trigger/repeat, plugged_in?, dir4/dir8 — всё родное остаётся рабочим.
#==============================================================================
module DualSenseMode
  module Hook
    def self.install
      return true if @installed
      unless defined?(WolfPad) && WolfPad.respond_to?(:xinput_get_state)
        Log.error("WolfPad hook not installed: WolfPad.get_state not found")
        return false
      end
      @installed = true
      true
    end

    def self.installed?
      @installed == true
    end

    # Вызывается вместо WolfPad.get_state(pad_index)
    def self.state_for(pad_index)
      cfg = DualSenseMode.config
      orig = WolfPad.xinput_get_state(pad_index)
      return orig if cfg.nil? || !cfg.enabled? || @failed
      mode = cfg.mode
      return orig if mode == "xinput"
      if mode == "auto" && orig && orig[0].to_i > 0
        return orig   # есть реальный XInput-пад — не мешаем ему
      end
      begin
        ds = poll_state
      rescue Exception => e
        # любая ошибка (например, платформа без Win32API/HID) — мод тихо выключается
        @failed = true
        Log.error("DualSense polling failed, mod disabled: #{e.class}: #{e.message} @ #{e.backtrace ? e.backtrace.first.to_s : ''}")
        return orig
      end
      ds || orig
    end

    def self.poll_state
      dev = (@device ||= HidDevice.new)
      raw = dev.poll
      if raw
        rep = Report.parse(raw)
        if rep.nil?
          Log.debug("unrecognized report: len=#{raw.bytesize} id=0x#{raw.getbyte(0).to_s(16)}")
        else
          tp = touchpad
          tp_active = tp.active?
          if tp_active != @tp_active
            @tp_active = tp_active
            Log.info("touchpad_mouse #{tp_active ? 'active' : 'inactive'}")
          end
          st = DualSenseMode.bridge.build(rep, tp_active)
          if tp_active
            tp.process(rep, (rep.b2 & 0x02) != 0)
          else
            tp.reset
          end
          @last_state = st
          log_state(rep, st)
        end
        return @last_state
      end
      return @last_state if dev.connected?
      @last_state = nil
    end

    def self.touchpad
      @touchpad ||= TouchpadMouse.new(DualSenseMode.config)
    end

    def self.log_state(rep, st)
      # квантуем стики, чтобы дрожание в покое не спамило лог
      sig = "#{st[1]},#{st[2]},#{st[3]},#{st[4] >> 12},#{st[5] >> 12},#{st[6] >> 12},#{st[7] >> 12}"
      return if sig == @last_sig
      @last_sig = sig
      return unless Log.debug_enabled?
      Log.debug("state buttons=0x#{st[1].to_s(16)} lt=#{st[2]} rt=#{st[3]} " +
                "l=#{st[4]},#{st[5]} r=#{st[6]},#{st[7]} | #{rep}")
    end
  end
end

#------------------------------------------------------------------------------
# Подмена WolfPad.get_state (только если игра предоставляет WolfPad)
#------------------------------------------------------------------------------
if defined?(WolfPad) && WolfPad.respond_to?(:get_state)
  module WolfPad
    class << self
      unless method_defined?(:xinput_get_state)
        alias_method :xinput_get_state, :get_state
      end
      def get_state(pad_index)
        DualSenseMode::Hook.state_for(pad_index)
      end
    end
  end
end

#------------------------------------------------------------------------------
# Необязательное переопределение мёртвой зоны стиков игры (PadConfig.deadzone)
#------------------------------------------------------------------------------
if defined?(PadConfig) && PadConfig.respond_to?(:deadzone)
  module PadConfig
    class << self
      unless method_defined?(:game_default_deadzone)
        alias_method :game_default_deadzone, :deadzone
      end
      def deadzone
        cfg = DualSenseMode.config
        if cfg && cfg.enabled? && cfg.deadzone
          cfg.deadzone
        else
          game_default_deadzone
        end
      end
    end
  end
end
