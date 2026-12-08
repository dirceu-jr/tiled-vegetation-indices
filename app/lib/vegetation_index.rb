require 'json'

class VegetationIndex

  include ColorMaps

  LUT_MUTEX = Mutex.new
  HISTOGRAM_BINS = 256
  HISTOGRAM_SMOOTH_SIGMA = 2.0
  HISTOGRAM_LOW_PERCENTILE = 0.005
  HISTOGRAM_HIGH_PERCENTILE = 0.995
  CLIP_LOW_PERCENTILE = 0.03
  CLIP_HIGH_PERCENTILE = 0.97

  def self.rdylgn_lut_image
    @rdylgn_lut_image || LUT_MUTEX.synchronize do
      @rdylgn_lut_image ||= Vips::Image.new_from_array(RdYlGn_lut).bandfold.cast(:uchar).copy(interpretation: :srgb)
    end
  end

  def self.index_statistics(index, filename, band_order=nil)
    index = index.gsub("-", "_")

    image = Vips::Image.new_from_file(filename)
    alpha, result = send(index, image, band_order)

    # Exclude transparent NoData pixels (alpha == 0) and non-finite values (NaN, ±Infinity)
    # so they do not skew percentiles, min/max, or histogram bins.
    sorted_result = finite_values(result, alpha).sort

    raw_min = sorted_result.first
    raw_max = sorted_result.last
    display_min = percentile(sorted_result, HISTOGRAM_LOW_PERCENTILE)
    display_max = percentile(sorted_result, HISTOGRAM_HIGH_PERCENTILE)

    clipped_min = percentile(sorted_result, CLIP_LOW_PERCENTILE)
    clipped_max = percentile(sorted_result, CLIP_HIGH_PERCENTILE)

    if !display_min.nil? && !display_max.nil? && !clipped_min.nil? && !clipped_max.nil?
      clip_span = clipped_max - clipped_min
      if clip_span > 0
        margin = clip_span * 0.35
        display_min = [display_min, clipped_min - margin].max
        display_max = [display_max, clipped_max + margin].min
      end
    end

    if !display_min.nil? && !display_max.nil? && display_min >= display_max
      display_min = raw_min
      display_max = raw_max
    end

    freqs_256 = build_histogram(sorted_result, display_min, display_max, HISTOGRAM_BINS)

    {
      min: display_min,
      max: display_max,
      raw_min: raw_min,
      raw_max: raw_max,
      clipped_min: clipped_min,
      clipped_max: clipped_max,
      histogram_256: freqs_256
    }
  end

  def self.percentile(sorted_values, p)
    return nil if sorted_values.empty?
    return sorted_values.first if sorted_values.length == 1

    rank = p * (sorted_values.length - 1)
    lower = rank.floor
    upper = rank.ceil
    weight = rank - lower
    sorted_values[lower] + (sorted_values[upper] - sorted_values[lower]) * weight
  end

  def self.build_histogram(values, min, max, bins = HISTOGRAM_BINS)
    freqs = Array.new(bins, 0)
    return freqs if values.empty? || min.nil? || max.nil?

    span = (max - min).to_f
    if span <= 0.0
      freqs[0] = values.length
      return freqs
    end

    values.each do |v|
      next if v < min || v > max

      bin = ((v - min) / span * bins).floor
      bin = bins - 1 if bin >= bins
      freqs[bin] += 1
    end

    smooth_histogram(freqs)
  end

  def self.smooth_histogram(freqs, sigma = HISTOGRAM_SMOOTH_SIGMA)
    return freqs if freqs.empty? || sigma <= 0

    radius = (sigma * 3).ceil
    weights = (-radius..radius).map { |d| Math.exp(-(d * d) / (2.0 * sigma * sigma)) }
    n = freqs.length

    Array.new(n) do |i|
      sum = 0.0
      wsum = 0.0
      (-radius..radius).each do |d|
        j = i + d
        next if j < 0 || j >= n

        w = weights[d + radius]
        sum += freqs[j] * w
        wsum += w
      end
      (sum / wsum).round(2)
    end
  end

  def self.finite_values(result, alpha = nil)
    values = result.cast(:float).write_to_memory.unpack("f*")
    if alpha.nil?
      values.select!(&:finite?)
      return values
    end

    alpha_values = alpha.cast(:float).write_to_memory.unpack("f*")
    filtered = []
    values.each_with_index do |v, i|
      filtered << v if alpha_values[i] > 0 && v.finite?
    end
    filtered
  end

  def self.bandsplit(image, band_order)
    if band_order == "GRN"
      second, first, third, alpha = image.bandsplit
    else
      first, second, third, alpha = image.bandsplit
    end
    [first, second, third, alpha]
  end

  def self.vari(image, band_order)
    r, g, b, alpha = bandsplit(image, band_order)
    index = (g - r) / (g + r - b)
    [alpha, index]
  end

  def self.ndvi(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    index = (nir - r) / (nir + r)
    [alpha, index]
  end

  def self.bai(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    index = (((r - 0.1) ** 2) + ((nir - 0.06) ** 2)) ** -1
    [alpha, index]
  end

  def self.gli(image, band_order)
    r, g, b, alpha = bandsplit(image, band_order)
    index = ((g * 2) - r - b) / ((g * 2) + r + b)
    [alpha, index]
  end

  def self.gndvi(image, band_order)
    _r, g, nir, alpha = bandsplit(image, band_order)
    index = (nir - g) / (nir + g)
    [alpha, index]
  end

  def self.ior(image, band_order)
    r, _g, b, alpha = bandsplit(image, band_order)
    index = r / b
    [alpha, index]
  end

  def self.savi(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    l = 0.5
    index = ((nir - r) / (nir + r + l)) * (1 + l)
    [alpha, index]
  end

  def self.mnli(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    l = 0.5
    index = (((nir ** 2) - r) * (1 + l)) / ((nir ** 2) + r + l)
    [alpha, index]
  end

  def self.msr(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    index = ((nir / r) - 1) / (((nir / r) ** 0.5) + 1)
    [alpha, index]
  end

  def self.rdvi(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    index = (nir - r) / ((nir + r) ** 0.5)
    [alpha, index]
  end

  def self.tdvi(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    index = ((nir - r) * 1.5) / (((nir ** 2) + r + 0.5) ** 0.5)
    [alpha, index]
  end

  def self.osavi(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    y = 0.16
    index = ((nir - r) / (nir + r + y)) * (1 + y)
    [alpha, index]
  end

  def self.ngri(image, band_order)
    r, g, _b, alpha = bandsplit(image, band_order)
    index = (g - r) / (g + r)
    [alpha, index]
  end

  def self.lai(image, band_order)
    r, _g, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    nir = nir / 255.0
    l = 0.5

    savi = ((nir - r) / (nir + r + l)) * (1 + l)
    index = -(((-savi + 0.69) / 0.59).log()) / 0.91

    [alpha, index]
  end

  def self.evi(image, band_order)
    r, b, nir, alpha = bandsplit(image, band_order)
    r = r / 255.0
    b = b / 255.0
    nir = nir / 255.0

    gc = 2.5
    l = 1.0
    c1 = 6.0
    c2 = 7.5

    index = ((nir - r) * gc) / (nir + (r * c1) - (b * c2) + l)

    [alpha, index]
  end

  def self.grvi(image, band_order)
    _r, g, nir, alpha = bandsplit(image, band_order)
    index = nir / g
    [alpha, index]
  end

  def self.ndwi(image, band_order)
    _r, g, nir, alpha = bandsplit(image, band_order)
    index = (g - nir) / (g + nir)
    [alpha, index]
  end

  def self.cvi(image, band_order)
    r, g, nir, alpha = bandsplit(image, band_order)
    index = (nir * r) / (g ** 2)
    [alpha, index]
  end

  def self.ci_g(image, band_order)
    _r, g, nir, alpha = bandsplit(image, band_order)
    index = (nir / g) - 1
    [alpha, index]
  end

  def self.apply_index(index, image, min=nil, max=nil, band_order=nil)

    index = index.gsub("-", "_")

    if image.class != Vips::Image
      image = Vips::Image.new_from_file(image)
    end

    alpha, result = send(index, image, band_order)

    min, max = prepare_minmax(result, min, max, alpha)

    # https://stats.stackexchange.com/questions/70801/how-to-normalize-data-to-0-1-range
    # This math is to "scale" a set (array) to values in 0->1 range
    # But... ~ Using min/max different then set min/max does "clip" results bellow or above min/max ~
    result = ((result-min) / (max-min).to_f) * 255

    rgb = result.maplut(rdylgn_lut_image)

    alpha.nil? ? rgb : rgb.bandjoin(alpha)
  end

  def self.prepare_minmax(result, min, max, alpha = nil)
    if min.nil? || max.nil?
      result_min, result_max = finite_values(result, alpha).minmax
      min = min.nil? ? (result_min || 0.0) : min.to_f
      max = max.nil? ? (result_max || 0.0) : max.to_f
    else
      min = min.to_f
      max = max.to_f
    end

    [min, max]
  end

  # we are resizing with ruby-vips (libvips) because
  # it uses much less memory than RMagick (ImageMagick)
  def self.resize_image(filename, thumb_filename)
    # only resize if thumb does not exists
    unless File.file?(thumb_filename)
      image = Vips::Image.new_from_file(filename)
      # OBS: may it be better to scale a variable size?
      scale = 500.to_f/image.width
      resized = image.resize(scale, kernel: :lanczos3)
      resized.write_to_file(thumb_filename)
    end
  end

  def self.run_and_store_indices_statistics(type_of, orthophoto_thumb, band_order)

    if type_of == :rgb
      to_run_indices = [:vari, :gli, :ior, :ngri]
    elsif type_of == :nir
      to_run_indices = [:ndvi, :savi, :mnli, :osavi, :bai, :msr, :rdvi, :tdvi, :lai]
    else
      to_run_indices = []
    end

    to_run_indices.each do |vi|
      index_statistics = VegetationIndex.index_statistics(vi.to_s, orthophoto_thumb, band_order)
      
      index_file = "#{Rails.root}/public/indices_statistics/#{vi.to_s}.json"

      File.open(index_file,"w") do |f|
        f.write(JSON.pretty_generate(index_statistics))
      end
    end

  end

  def self.generate_orthophoto_statistics(type_of, orthophoto_path, band_order)
    # check orthophoto existence
    if File.file?(orthophoto_path)

      orthophoto_thumb = orthophoto_path.sub(".png", "_thumb.png")

      # resize and used resized to generate statistics
      # tests showed this is way than on full orthophoto and result are quite similar
      resize_image(orthophoto_path, orthophoto_thumb)

      run_and_store_indices_statistics(type_of, orthophoto_thumb, band_order)
    end
  end

end
