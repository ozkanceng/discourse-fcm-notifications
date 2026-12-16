# frozen_string_literal: true

module DiscourseFcmNotifications
  # Checks a shared board picture by its content, not by its name: PNG or JPEG,
  # exactly 1200x630, at most 1 MB.
  module ShareImage
    MAX_BYTES = 1_048_576
    SIZE = [1200, 630].freeze
    PNG = "\x89PNG\r\n\x1A\n".b.freeze

    module_function

    # The content type, or nil for anything else.
    def type(bytes)
      bytes = bytes.to_s.b
      return nil if bytes.bytesize > MAX_BYTES
      return 'image/png' if bytes.start_with?(PNG) && bytes[12, 4] == 'IHDR' && bytes[16, 8].unpack('NN') == SIZE
      return 'image/jpeg' if jpeg_size(bytes) == SIZE
      nil
    end

    # Walks the JPEG segments up to the one that holds the size.
    def jpeg_size(bytes)
      return nil unless bytes.start_with?("\xFF\xD8\xFF".b)
      at = 2
      while at + 9 <= bytes.bytesize
        return nil unless bytes.getbyte(at) == 0xFF
        marker = bytes.getbyte(at + 1)
        if marker.between?(0xC0, 0xCF) && ![0xC4, 0xC8, 0xCC].include?(marker)
          height, width = bytes[at + 5, 4].unpack('nn')
          return [width, height]
        end
        length = bytes[at + 2, 2].unpack1('n')
        return nil if length < 2
        at += 2 + length
      end
      nil
    end
  end
end
