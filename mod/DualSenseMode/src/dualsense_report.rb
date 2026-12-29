# encoding: utf-8
#==============================================================================
# Разбор HID-отчётов DualSense (VID 054C, PID 0CE6 / 0DF2).
# Раскладки (проверено на устройстве, см. docs/dualsense-protocol.md):
#   id 0x01, len 78 или 10  -> BT "simple":  стики [1..4], face+hat [5],
#                              buttons1 [6], buttons2 [7], L2 [8], R2 [9]
#   id 0x01, len >= 64      -> USB extended: стики [1..4], L2 [5], R2 [6],
#                              counter [7], face+hat [8], buttons1 [9], buttons2 [10]
#   id 0x31, len >= 64      -> BT extended:  то же со смещения 2
#==============================================================================
module DualSenseMode
  class Report
    attr_reader :id, :len, :layout
    attr_reader :lx, :ly, :rx, :ry       # 0..255, центр ~128
    attr_reader :face                    # старший ниббл байта face+hat: 1=□ 2=✕ 4=○ 8=△
    attr_reader :hat                     # младший ниббл: 0=вверх .. 7=вверх-влево, 8=нейтраль
    attr_reader :b1                      # 0x01 L1, 0x02 R1, 0x04 L2, 0x08 R2,
                                         # 0x10 Create, 0x20 Options, 0x40 L3, 0x80 R3
    attr_reader :b2                      # 0x01 PS, 0x02 тачпад
    attr_reader :l2, :r2                 # аналог 0..255
    attr_reader :counter
    # тачпад (если есть в отчёте): down — палец на панели, x/y — 0..1919 / 0..1079
    attr_reader :tp1_down, :tp1_x, :tp1_y
    attr_reader :tp2_down, :tp2_x, :tp2_y

    def initialize(fields)
      @id = fields[:id]
      @len = fields[:len]
      @layout = fields[:layout]
      @lx = fields[:lx]
      @ly = fields[:ly]
      @rx = fields[:rx]
      @ry = fields[:ry]
      @face = fields[:face]
      @hat = fields[:hat]
      @b1 = fields[:b1]
      @b2 = fields[:b2]
      @l2 = fields[:l2]
      @r2 = fields[:r2]
      @counter = fields[:counter]
      @tp1_down = fields[:tp1_down] == true
      @tp1_x = fields[:tp1_x].to_i
      @tp1_y = fields[:tp1_y].to_i
      @tp2_down = fields[:tp2_down] == true
      @tp2_x = fields[:tp2_x].to_i
      @tp2_y = fields[:tp2_y].to_i
    end

    # Поля тачпада лежат в «extended»-части payload (p32..p39).
    # base — смещение payload в отчёте: 1 для USB (id 0x01, 64), 2 для BT simple-78 и 0x31.
    def self.touch_fields(str, base)
      return {} if str.bytesize < base + 40
      c1 = str.getbyte(base + 32).to_i
      d10 = str.getbyte(base + 33).to_i
      d11 = str.getbyte(base + 34).to_i
      d12 = str.getbyte(base + 35).to_i
      c2 = str.getbyte(base + 36).to_i
      d20 = str.getbyte(base + 37).to_i
      d21 = str.getbyte(base + 38).to_i
      d22 = str.getbyte(base + 39).to_i
      {
        :tp1_down => (c1 & 0x80) == 0,
        :tp1_x => d10 | ((d11 & 0x0F) << 8),
        :tp1_y => (d11 >> 4) | (d12 << 4),
        :tp2_down => (c2 & 0x80) == 0,
        :tp2_x => d20 | ((d21 & 0x0F) << 8),
        :tp2_y => (d21 >> 4) | (d22 << 4)
      }
    end

    # Возвращает Report или nil, если отчёт не распознан.
    def self.parse(str)
      return nil if str.nil?
      len = str.bytesize
      return nil if len < 10
      id = str.getbyte(0)

      if id == 0x31 && len >= 64
        base = 2
        l2 = str.getbyte(base + 4).to_i
        r2 = str.getbyte(base + 5).to_i
        b1 = str.getbyte(base + 8).to_i
        b2 = str.getbyte(base + 9).to_i & 0x03
        face_hat = str.getbyte(base + 7).to_i
        return new({:id => id, :len => len, :layout => "bt_ext",
                   :lx => str.getbyte(base + 0).to_i, :ly => str.getbyte(base + 1).to_i,
                   :rx => str.getbyte(base + 2).to_i, :ry => str.getbyte(base + 3).to_i,
                   :face => (face_hat >> 4) & 0x0F, :hat => face_hat & 0x0F,
                   :b1 => b1, :b2 => b2, :l2 => l2, :r2 => r2,
                   :counter => str.getbyte(base + 6).to_i}.merge(touch_fields(str, 2)))
      end

      if id == 0x01 && (len == 78 || len == 10)
        face_hat = str.getbyte(5).to_i
        return new({:id => id, :len => len, :layout => "simple",
                   :lx => str.getbyte(1).to_i, :ly => str.getbyte(2).to_i,
                   :rx => str.getbyte(3).to_i, :ry => str.getbyte(4).to_i,
                   :face => (face_hat >> 4) & 0x0F, :hat => face_hat & 0x0F,
                   :b1 => str.getbyte(6).to_i, :b2 => str.getbyte(7).to_i & 0x03,
                   :l2 => str.getbyte(8).to_i, :r2 => str.getbyte(9).to_i,
                   :counter => (str.getbyte(7).to_i >> 2) & 0x3F}.merge(touch_fields(str, 2)))
      end

      if id == 0x01 && len >= 64
        face_hat = str.getbyte(8).to_i
        return new({:id => id, :len => len, :layout => "usb_ext",
                   :lx => str.getbyte(1).to_i, :ly => str.getbyte(2).to_i,
                   :rx => str.getbyte(3).to_i, :ry => str.getbyte(4).to_i,
                   :face => (face_hat >> 4) & 0x0F, :hat => face_hat & 0x0F,
                   :b1 => str.getbyte(9).to_i, :b2 => str.getbyte(10).to_i & 0x03,
                   :l2 => str.getbyte(5).to_i, :r2 => str.getbyte(6).to_i,
                   :counter => str.getbyte(7).to_i}.merge(touch_fields(str, 1)))
      end

      nil
    end

    # Короткая подпись для лога
    def to_s
      "layout=#{@layout} id=0x#{@id.to_s(16)} len=#{@len} face=0x#{@face.to_s(16)} hat=#{@hat} " +
        "b1=0x#{@b1.to_s(16)} b2=0x#{@b2.to_s(16)} l2=#{@l2} r2=#{@r2} " +
        "l=#{@lx},#{@ly} r=#{@rx},#{@ry}"
    end
  end
end
