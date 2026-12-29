# encoding: utf-8
#==============================================================================
# Простой файловый лог мода. Никогда не бросает исключений наружу.
#==============================================================================
module DualSenseMode
  module Log
    LOG_NAME = "DualSenseMode.log" unless const_defined?(:LOG_NAME)
    MAX_SIZE = 256 * 1024 unless const_defined?(:MAX_SIZE)

    def self.path
      DualSenseMode.root + LOG_NAME
    end

    def self.write(level, msg)
      begin
        p = path
        if File.exist?(p) && File.size(p) > MAX_SIZE
          File.delete(p)
        end
        File.open(p, "a") do |f|
          f.write("[#{Time.now.strftime('%Y-%m-%d %H:%M:%S')}] #{level}: #{msg}\n")
        end
      rescue Exception
        # лог не должен ронять игру
      end
      nil
    end

    def self.info(msg)
      write("INFO", msg)
    end

    def self.error(msg)
      write("ERROR", msg)
    end

    def self.debug_enabled?
      cfg = DualSenseMode.config
      !cfg.nil? && cfg.debug_log?
    end

    def self.debug(msg)
      write("DEBUG", msg) if debug_enabled?
    end
  end
end
