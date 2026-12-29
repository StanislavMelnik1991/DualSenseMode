# encoding: utf-8
#==============================================================================
# Конфигурация мода: config.ini рядом с DualSenseMode.rb
# Формат: key = value, комментарии # и ;, регистр ключей не важен.
#==============================================================================
module DualSenseMode
  class Config
    DEFAULT_TEXT = <<CONF unless const_defined?(:DEFAULT_TEXT)
# DualSenseMode — настройки мода (файл создаётся автоматически)
#
# enabled          true|false  — включён ли мод
# mode             auto|dualsense|xinput
#                    auto      — читать DualSense, но уступить реальному XInput-паду
#                    dualsense — всегда читать DualSense (если нет — фолбэк на XInput)
#                    xinput    — мод выключен, только родной XInput
# deadzone         пусто|число  — переопределить PadConfig.deadzone игры (0..1);
#                    пусто = как в игре (0.7: движение стиком с ~70% отклонения)
# swap_face        true|false  — поменять местами ✕ (A) и ○ (B)
# ps_as            none|back|start|a|b|x|y|lb|rb|lt|rt|l3|r3 — кнопка PS
# touchpad_as      none|back|start|a|b|x|y|lb|rb|lt|rt|l3|r3 — нажатие на тачпад
# touchpad_mouse   off|on      — тачпад как мышь: палец на тачпаде двигает курсор,
#                    клик тачпада = ЛКМ. Работает только при включённом в игре режиме
#                    мыши (MouseEnable = ON); пока режим выключен, клик работает как touchpad_as.
# touchpad_sensitivity 0.1..5  — чувствительность тачпада (1.0 = 1:1 к экрану 1920x1080)
# trigger_threshold 0..1       — порог цифрового срабатывания L2/R2
# debug_log        true|false  — писать в DualSenseMode.log каждое изменение состояния
enabled = true
mode = auto
deadzone =
swap_face = false
ps_as = start
touchpad_as = back
touchpad_mouse = off
touchpad_sensitivity = 1.0
trigger_threshold = 0.5
debug_log = false
CONF

    DEFAULTS = {
      "enabled" => "true",
      "mode" => "auto",
      "deadzone" => "",
      "swap_face" => "false",
      "ps_as" => "start",
      "touchpad_as" => "back",
      "touchpad_mouse" => "off",
      "touchpad_sensitivity" => "1.0",
      "trigger_threshold" => "0.5",
      "debug_log" => "false"
    } unless const_defined?(:DEFAULTS)

    def initialize(path)
      @path = path
      @values = DEFAULTS.dup
      load_file
    end

    def load_file
      unless File.exist?(@path)
        begin
          File.open(@path, "wb") { |f| f.write(DEFAULT_TEXT) }
          Log.info("config.ini created with defaults: #{@path}")
        rescue Exception => e
          Log.error("cannot create config.ini: #{e.message}")
        end
        return
      end
      begin
        File.open(@path, "rb").each_line do |line|
          line = line.strip
          next if line.empty?
          next if line[0, 1] == "#" || line[0, 1] == ";"
          next unless line.include?("=")
          k, v = line.split("=", 2)
          next if k.nil?
          key = k.strip.downcase
          val = (v || "").strip
          @values[key] = val if DEFAULTS.key?(key)
        end
      rescue Exception => e
        Log.error("cannot read config.ini: #{e.message}")
      end
    end

    def raw(key)
      @values[key]
    end

    def bool(key)
      v = @values[key].to_s.strip.downcase
      v == "true" || v == "1" || v == "yes" || v == "on"
    end

    def enabled?
      bool("enabled")
    end

    def debug_log?
      bool("debug_log")
    end

    def swap_face?
      bool("swap_face")
    end

    def mode
      m = @values["mode"].to_s.strip.downcase
      return m if %w[auto dualsense xinput].include?(m)
      "auto"
    end

    def ps_as
      norm_target(@values["ps_as"])
    end

    def touchpad_as
      norm_target(@values["touchpad_as"])
    end

    def touchpad_mouse?
      v = @values["touchpad_mouse"].to_s.strip.downcase
      v == "on" || v == "true" || v == "1"
    end

    def touchpad_sensitivity
      f = @values["touchpad_sensitivity"].to_f
      return 1.0 if f <= 0.0
      f > 5.0 ? 5.0 : f
    end

    def deadzone
      v = @values["deadzone"].to_s.strip
      return nil if v.empty?
      f = v.to_f
      return nil if f <= 0.0
      f > 0.95 ? 0.95 : f
    end

    def trigger_threshold
      f = @values["trigger_threshold"].to_f
      return 0.5 if f <= 0.0
      f > 1.0 ? 1.0 : f
    end

    def norm_target(v)
      t = v.to_s.strip.downcase
      valid = %w[none back start a b x y lb rb lt rt l3 r3]
      valid.include?(t) ? t : "none"
    end
  end
end
