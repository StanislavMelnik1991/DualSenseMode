# encoding: utf-8
#==============================================================================
# HID-слой: поиск DualSense через SetupAPI, открытие через CreateFileA,
# чтение input-отчётов через overlapped ReadFile (без блокировки кадра).
# Только системные DLL: kernel32, hid, setupapi. 32-битные размеры структур.
#==============================================================================
module DualSenseMode
  class HidDevice
    SONY_VID = 0x054C unless const_defined?(:SONY_VID)
    PIDS = [0x0CE6, 0x0DF2] unless const_defined?(:PIDS)

    GENERIC_READ = 0x80000000
    GENERIC_WRITE = 0x40000000
    FILE_SHARE_RW = 3
    OPEN_EXISTING = 3
    FILE_FLAG_OVERLAPPED = 0x40000000
    ERROR_IO_PENDING = 997
    ERROR_IO_INCOMPLETE = 996
    DIGCF_PRESENT = 0x02
    DIGCF_DEVICEINTERFACE = 0x10
    WAIT_OBJECT_0 = 0
    WAIT_TIMEOUT = 0x102
    INVALID_HANDLE = 0xFFFFFFFF
    MAX_READS_PER_POLL = 32
    REOPEN_INTERVAL = 1.0

    attr_reader :report_len, :layout_hint

    def initialize
      @handle = nil
      @event = nil
      @overlapped = nil
      @buffer = nil
      @report_len = 0
      @pending = false
      @retry_after = 0.0
      @available = false
      @path = nil
      @write_handle = nil
      @api = {}
      init_api
    end

    def available?
      @available
    end

    def connected?
      !@handle.nil?
    end

    # Возвращает строку с последним полученным отчётом или nil.
    def poll
      return nil unless @available
      begin
        poll_inner
      rescue Exception => e
        Log.error("HID poll failed, HID disabled: #{e.class}: #{e.message}")
        begin
          close
        rescue Exception
        end
        @available = false
        nil
      end
    end

    def poll_inner
      if @handle.nil?
        now = Time.now.to_f
        return nil if now < @retry_after
        @retry_after = now + REOPEN_INTERVAL
        return nil unless try_open
      end

      latest = nil
      MAX_READS_PER_POLL.times do
        break unless @pending
        r = @api[:wait].call(@event, 0)
        break if r == WAIT_TIMEOUT
        break if r != WAIT_OBJECT_0

        got = "\0\0\0\0"
        ok = @api[:overlapped_result].call(@handle, @overlapped, got, 0)
        n = got.unpack("L")[0].to_i
        if ok == 0
          err = @api[:last_error].call
          break if err == ERROR_IO_PENDING || err == ERROR_IO_INCOMPLETE
          Log.info("DualSense read failed (err=#{err}), closing device")
          close
          return nil
        end
        latest = @buffer[0, n].dup if n > 0
        unless start_read
          Log.info("DualSense read restart failed, closing device")
          close
          return nil
        end
      end
      latest
    end

    def close
      if @handle
        begin
          @api[:cancel_io].call(@handle)
          @api[:close_handle].call(@handle)
        rescue Exception
        end
      end
      if @event
        begin
          @api[:close_handle].call(@event)
        rescue Exception
        end
      end
      @handle = nil
      @event = nil
      @overlapped = nil
      @buffer = nil
      @pending = false
      @retry_after = Time.now.to_f + REOPEN_INTERVAL
      nil
    end

    # CRC32 (poly 0xEDB88320) для выходных отчётов Bluetooth
    CRC_TABLE = (0..255).map do |i|
      c = i
      8.times { c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1) }
      c
    end unless const_defined?(:CRC_TABLE)

    def crc32_update(crc, data)
      crc ^= 0xFFFFFFFF
      data.each_byte do |b|
        crc = CRC_TABLE[(crc ^ b) & 0xFF] ^ (crc >> 8)
      end
      crc ^ 0xFFFFFFFF
    end

    # Перевести DualSense (Bluetooth) в расширенный режим: отчёты 0x31 с
    # сенсорами и тачпадом. Шлём валидный output report 0x31 (пустые эффекты)
    # с CRC32 по (0xA2 + данные) в конце — как SDL/DS4Windows.
    def send_bt_init_report
      data = "\0" * 78
      data[0, 3] = [0x31, 0x00, 0x10].pack("C3")
      hdr = [0xA2].pack("C")
      crc = crc32_update(crc32_update(0, hdr), data[0, 74])
      data[74, 4] = [crc].pack("L")
      written = "\0\0\0\0"
      ok = @api[:write_file].call(@write_handle, data, 78, written, 0)
      if ok == 0
        Log.info("BT enhanced-mode report failed (err=#{@api[:last_error].call})")
      else
        Log.info("BT enhanced mode requested (output report 0x31)")
      end
    rescue Exception => e
      Log.error("send_bt_init_report failed: #{e.class}: #{e.message}")
    end

    private

    def init_api
      @api[:create_file]     = Win32API.new("kernel32", "CreateFileA", "pllplll", "l")
      @api[:read_file]       = Win32API.new("kernel32", "ReadFile", "lplpp", "l")
      @api[:write_file]      = Win32API.new("kernel32", "WriteFile", "lplpp", "l")
      @api[:overlapped_result] = Win32API.new("kernel32", "GetOverlappedResult", "lppl", "l")
      @api[:create_event]    = Win32API.new("kernel32", "CreateEventA", "pllp", "l")
      @api[:reset_event]     = Win32API.new("kernel32", "ResetEvent", "l", "l")
      @api[:wait]            = Win32API.new("kernel32", "WaitForSingleObject", "ll", "l")
      @api[:cancel_io]       = Win32API.new("kernel32", "CancelIo", "l", "l")
      @api[:close_handle]    = Win32API.new("kernel32", "CloseHandle", "l", "l")
      @api[:last_error]      = Win32API.new("kernel32", "GetLastError", "", "l")

      @api[:get_hid_guid]    = Win32API.new("hid", "HidD_GetHidGuid", "p", "v")
      @api[:get_attributes]  = Win32API.new("hid", "HidD_GetAttributes", "lp", "l")
      @api[:get_preparsed]   = Win32API.new("hid", "HidD_GetPreparsedData", "lp", "l")
      @api[:get_caps]        = Win32API.new("hid", "HidP_GetCaps", "pp", "l")
      @api[:free_preparsed]  = Win32API.new("hid", "HidD_FreePreparsedData", "p", "l")

      @api[:class_devs]      = Win32API.new("setupapi", "SetupDiGetClassDevsA", "ppll", "l")
      @api[:enum_iface]      = Win32API.new("setupapi", "SetupDiEnumDeviceInterfaces", "lpplp", "l")
      @api[:detail]          = Win32API.new("setupapi", "SetupDiGetDeviceInterfaceDetailA", "lpplpp", "l")
      @api[:destroy_devs]    = Win32API.new("setupapi", "SetupDiDestroyDeviceInfoList", "l", "l")
      @available = true
    rescue Exception => e
      @available = false
      Log.error("HID API init failed: #{e.class}: #{e.message}")
    end

    def try_open
      guid = "\0" * 16
      @api[:get_hid_guid].call(guid)
      hdev = @api[:class_devs].call(guid, 0, 0, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE)
      if hdev.nil? || hdev == 0 || hdev == -1 || hdev == INVALID_HANDLE
        Log.debug("SetupDiGetClassDevsA failed (err=#{@api[:last_error].call})")
        return false
      end
      opened = false
      begin
        idx = 0
        loop do
          did = "\0" * 28
          did[0, 4] = [28].pack("L")
          ok = @api[:enum_iface].call(hdev, 0, guid, idx, did)
          break if ok == 0
          idx += 1

          req = "\0\0\0\0"
          @api[:detail].call(hdev, did, 0, 0, req, 0)
          need = req.unpack("L")[0].to_i
          next if need <= 5 || need > 8192
          detail = "\0" * need
          detail[0, 4] = [5].pack("L")   # sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_A) на x86
          ok2 = @api[:detail].call(hdev, did, detail, need, 0, 0)
          next if ok2 == 0
          path = detail[4, need - 4].unpack("Z*")[0]
          next if path.nil? || path.empty?
          next unless path.downcase.include?("054c")
          if open_path(path)
            opened = true
            break
          end
        end
      rescue Exception => e
        Log.error("HID enumerate failed: #{e.class}: #{e.message}")
      ensure
        begin
          @api[:destroy_devs].call(hdev)
        rescue Exception
        end
      end
      @open_attempts = (@open_attempts || 0) + 1
      if !opened && (@open_attempts == 1 || @open_attempts % 10 == 0)
        Log.debug("no DualSense HID device found (attempt #{@open_attempts})")
      end
      opened
    end

    def open_path(path)
      h = @api[:create_file].call(path + "\0", GENERIC_READ, FILE_SHARE_RW, 0, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0)
      if h.nil? || h == 0 || h == -1 || h == INVALID_HANDLE
        Log.debug("CreateFileA failed (err=#{@api[:last_error].call}) path=#{path}")
        return false
      end

      attr = "\0" * 12
      attr[0, 4] = [12].pack("L")
      @api[:get_attributes].call(h, attr)
      vid = attr[4, 2].unpack("S")[0].to_i
      pid = attr[6, 2].unpack("S")[0].to_i
      unless vid == SONY_VID && PIDS.include?(pid)
        @api[:close_handle].call(h)
        return false
      end

      pp = "\0\0\0\0"
      ok = @api[:get_preparsed].call(h, pp)
      if ok == 0
        Log.debug("HidD_GetPreparsedData failed (err=#{@api[:last_error].call})")
        @api[:close_handle].call(h)
        return false
      end
      caps = "\0" * 64
      @api[:get_caps].call(pp.unpack("L")[0], caps)
      report_len = caps[4, 2].unpack("S")[0].to_i
      @api[:free_preparsed].call(pp.unpack("L")[0])
      if report_len < 10 || report_len > 1024
        Log.debug("unexpected input report length #{report_len}")
        @api[:close_handle].call(h)
        return false
      end

      ev = @api[:create_event].call(0, 1, 0, 0)   # manual-reset, несигнальное
      if ev.nil? || ev == 0 || ev == INVALID_HANDLE
        Log.debug("CreateEventA failed (err=#{@api[:last_error].call})")
        @api[:close_handle].call(h)
        return false
      end

      @handle = h
      @event = ev
      @overlapped = "\0" * 20
      @overlapped[16, 4] = [ev].pack("L")
      @report_len = report_len
      @buffer = "\0" * report_len
      @pending = false
      @path = path

      unless start_read
        Log.info("DualSense opened but first read failed (err=#{@api[:last_error].call})")
        close
        return false
      end

      Log.info("DualSense connected: vid=0x#{vid.to_s(16)} pid=0x#{pid.to_s(16)} inputReport=#{report_len} bytes")

      # Bluetooth: переводим пад в расширенный режим (0x31), чтобы получать
      # координаты тачпада и сенсоры (в simple-режиме 0x01 их нет).
      if path.downcase.include?("00001124")
        @write_handle = open_write_handle(path)
        if @write_handle
          send_bt_init_report
          @api[:close_handle].call(@write_handle)
          @write_handle = nil
        end
      end
      true
    end

    def open_write_handle(path)
      h = @api[:create_file].call(path + "\0", GENERIC_WRITE, FILE_SHARE_RW, 0, OPEN_EXISTING, 0, 0)
      if h.nil? || h == 0 || h == -1 || h == INVALID_HANDLE
        Log.info("CreateFileA(write) failed (err=#{@api[:last_error].call})")
        return nil
      end
      h
    end

    def start_read
      @api[:reset_event].call(@event)
      ok = @api[:read_file].call(@handle, @buffer, @report_len, 0, @overlapped)
      if ok == 0
        err = @api[:last_error].call
        if err != ERROR_IO_PENDING
          return false
        end
      end
      @pending = true
      true
    end
  end
end
