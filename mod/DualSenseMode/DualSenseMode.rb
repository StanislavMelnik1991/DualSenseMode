# encoding: utf-8
#==============================================================================
# DualSenseMode — поддержка геймпада DualSense (PS5) для LonaRPG
#------------------------------------------------------------------------------
# Точка входа мода. Подключает src/*.rb и ставит шим на WolfPad.get_state
# (Data/Scripts/Frames/RVscript/2000_GamePad.rb), отдавая состояние DualSense
# в XInput-формате. Никаких внешних DLL/драйверов не требует.
#==============================================================================

module DualSenseMode
  VERSION = "0.1.0" unless const_defined?(:VERSION)
  ROOT = File.expand_path(File.dirname(__FILE__)) + "/" unless const_defined?(:ROOT)

  def self.root
    ROOT
  end

  def self.config
    @config
  end

  def self.bridge
    @bridge
  end

  def self.log_raw(text)
    begin
      File.open(ROOT + "DualSenseMode.log", "a") { |f| f.write(text + "\n") }
    rescue Exception
    end
  end

  def self.start
    @config = Config.new(ROOT + "config.ini")
    @bridge = XInputBridge.new(@config)
    Log.info("DualSenseMode #{VERSION} loaded (enabled=#{@config.enabled?} mode=#{@config.mode})")
    Log.info("platform=#{RUBY_PLATFORM} win32api=#{defined?(Win32API) ? 'yes' : 'no'}") if defined?(RUBY_PLATFORM)
    if @config.enabled? && Hook.install
      Log.info("WolfPad hook installed")
    end
  rescue Exception => e
    log_raw("ERROR: start failed: #{e.class}: #{e.message} @ #{e.backtrace ? e.backtrace.join(' | ') : ''}")
  end
end

# Подключаем части мода сами (через eval), чтобы ошибка загрузки попала в лог,
# а не в модальное окно msgbox из игрового load_script.
%w[src/logger.rb src/config.rb src/dualsense_report.rb src/xinput_bridge.rb src/hid_device.rb src/mouse_emitter.rb src/touchpad_mouse.rb src/input_hook.rb].each do |rel|
  begin
    path = DualSenseMode::ROOT + rel
    eval(File.open(path, "rb") { |f| f.read }, TOPLEVEL_BINDING, path)
  rescue Exception => e
    DualSenseMode.log_raw("ERROR: load #{rel} failed: #{e.class}: #{e.message} @ #{e.backtrace ? e.backtrace.join(' | ') : ''}")
  end
end

DualSenseMode.start
