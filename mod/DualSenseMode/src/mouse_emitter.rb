# encoding: utf-8
#==============================================================================
# Эмуляция мыши через user32!mouse_event (относительное движение + ЛКМ).
# Используется только для режима "тачпад как мышь" (config: touchpad_mouse = on).
#==============================================================================
module DualSenseMode
  class MouseEmitter
    MOUSEEVENTF_MOVE = 0x0001 unless const_defined?(:MOUSEEVENTF_MOVE)
    MOUSEEVENTF_LEFTDOWN = 0x0002 unless const_defined?(:MOUSEEVENTF_LEFTDOWN)
    MOUSEEVENTF_LEFTUP = 0x0004 unless const_defined?(:MOUSEEVENTF_LEFTUP)
    SM_CXSCREEN = 0 unless const_defined?(:SM_CXSCREEN)
    SM_CYSCREEN = 1 unless const_defined?(:SM_CYSCREEN)

    def initialize
      @mouse_event = Win32API.new("user32", "mouse_event", "lllll", "v")
      @get_metrics = Win32API.new("user32", "GetSystemMetrics", "l", "l")
      @available = true
    rescue Exception => e
      @available = false
      Log.error("MouseEmitter init failed: #{e.class}: #{e.message}")
    end

    def available?
      @available
    end

    def screen_width
      @get_metrics.call(SM_CXSCREEN)
    end

    def screen_height
      @get_metrics.call(SM_CYSCREEN)
    end

    def move(dx, dy)
      return unless @available
      return if dx == 0 && dy == 0
      @mouse_event.call(MOUSEEVENTF_MOVE, dx.to_i, dy.to_i, 0, 0)
    end

    def left_down
      @mouse_event.call(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0) if @available
    end

    def left_up
      @mouse_event.call(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0) if @available
    end
  end
end
