module Pgvector
  class SparseVector
    attr_reader :dimensions, :indices, :values

    NO_DEFAULT = Object.new

    def initialize(value, dimensions = NO_DEFAULT)
      if value.is_a?(Hash)
        if dimensions == NO_DEFAULT
          raise ArgumentError, "missing dimensions"
        end
        from_hash(value, dimensions)
      else
        unless dimensions == NO_DEFAULT
          raise ArgumentError, "extra argument"
        end
        from_array(value)
      end
    end

    def to_s
      "{#{@indices.zip(@values).map { |i, v| "#{i.to_i + 1}:#{v.to_f}" }.join(",")}}/#{@dimensions.to_i}"
    end

    def to_a
      arr = Array.new(dimensions, 0.0)
      @indices.zip(@values) do |i, v|
        arr[i] = v
      end
      arr
    end

    def to_binary
      nnz = @indices.size
      buffer = [dimensions, nnz, 0].pack("l>l>l>")
      @indices.pack("l>#{nnz}", buffer: buffer)
      @values.pack("g#{nnz}", buffer: buffer)
      buffer
    end

    def ==(other)
      eql?(other)
    end

    def eql?(other)
      other.is_a?(self.class) && dimensions == other.dimensions && indices == other.indices && values == other.values
    end

    def hash
      [dimensions, indices, values].hash
    end

    private

    def from_hash(data, dimensions)
      elements =
        data.map do |i, v|
          unless i.is_a?(Integer)
            raise TypeError, "index must be integer"
          end
          [i, v.to_f]
        end
      from_elements(elements, dimensions.to_i)
    end

    def from_array(arr)
      arr = arr.to_a
      @dimensions = arr.size
      @indices = []
      @values = []
      arr.each_with_index do |v, i|
        v = v.to_f
        if v != 0
          @indices << i
          @values << v
        end
      end
    end

    def from_elements(elements, dimensions)
      if dimensions < 0
        raise ArgumentError, "negative dimensions"
      end

      if elements.any? { |i, _| i < 0 || i >= dimensions }
        raise ArgumentError, "index out of bounds"
      end

      elements.sort!

      elements.each_cons(2) do |(i, _), (j, _)|
        if i == j
          raise ArgumentError, "duplicate index"
        end
      end

      elements.reject! { |_, v| v == 0 }

      @dimensions = dimensions
      @indices = elements.map(&:first)
      @values = elements.map(&:last)
    end

    class << self
      def from_text(string)
        string = string.to_str
        elements, dimensions = string.split("/", 2)
        if elements.nil? || dimensions.nil? || elements[0] != "{" || elements[-1] != "}"
          raise ArgumentError, "malformed sparsevec literal"
        end

        arr = []
        elements[1..-2].split(",").each do |e|
          index, value = e.split(":", 2)
          arr << [Integer(index, 10) - 1, Float(value)]
        end
        allocate.tap do |vec|
          vec.send(:from_elements, arr, Integer(dimensions, 10))
        end
      end

      def from_binary(string)
        string = string.to_str
        if string.bytesize < 12
          raise ArgumentError, "invalid length"
        end

        dim, nnz, unused = string.unpack("l>l>l>")
        if string.bytesize != 12 + 8 * nnz
          raise ArgumentError, "invalid length"
        end
        if unused != 0
          raise ArgumentError, "expected unused to be 0"
        end

        indices = string.unpack("l>#{nnz}", offset: 12)
        values = string.unpack("g#{nnz}", offset: 12 + nnz * 4)
        allocate.tap do |vec|
          vec.send(:from_elements, indices.zip(values), dim)
        end
      end
    end
  end
end
