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
        data.filter_map do |i, v|
          # ensures no duplicate indices
          unless i.is_a?(Integer)
            raise TypeError, "sparsevec index must be integer"
          end
          v = v.to_f
          [i, v] if v != 0
        end
      elements.sort!
      @dimensions = dimensions.to_i
      @indices = elements.map(&:first)
      @values = elements.map(&:last)
      validate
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

    def validate
      if @dimensions < 0
        raise ArgumentError, "sparsevec cannot have negative dimensions"
      end

      if @indices.any? { |i| i < 0 || i >= @dimensions }
        raise ArgumentError, "sparsevec index out of bounds"
      end
    end

    def validate_from
      @indices.each_cons(2) do |i, j|
        if i >= j
          if i == j
            raise ArgumentError, "sparsevec indices must not contain duplicates"
          else
            raise ArgumentError, "sparsevec indices must be in ascending order"
          end
        end
      end

      if @values.any?(&:zero?)
        raise ArgumentError, "sparsevec cannot contain zero values"
      end
    end

    class << self
      def from_text(string)
        string = string.to_str
        elements, dimensions = string.split("/", 2)
        if elements.nil? || dimensions.nil? || elements[0] != "{" || elements[-1] != "}"
          raise ArgumentError, "malformed sparsevec literal"
        end

        indices = []
        values = []
        elements[1..-2].split(",").each do |e|
          index, value = e.split(":", 2)
          indices << Integer(index, 10) - 1
          values << Float(value)
        end
        from_parts(Integer(dimensions, 10), indices, values)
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
        from_parts(dim, indices, values)
      end

      private

      def from_parts(dimensions, indices, values)
        allocate.tap do |vec|
          vec.instance_variable_set(:@dimensions, dimensions)
          vec.instance_variable_set(:@indices, indices)
          vec.instance_variable_set(:@values, values)
          vec.send(:validate)
          vec.send(:validate_from)
        end
      end
    end
  end
end
