class VegetationIndexController < ApplicationController
  def index
    tile = params[:tile]
    tile_path = "#{Rails.root}/public/#{tile}"
    return head :not_found unless File.file?(tile_path)

    tile_mtime = File.mtime(tile_path)
    expires_in 1.day, public: true

    if stale?(
      etag: [params[:index], tile, params[:min], params[:max], params[:band_order], tile_mtime],
      last_modified: tile_mtime,
      public: true
    )
      data = VegetationIndex.apply_index(params[:index], tile_path, params[:min], params[:max], params[:band_order])
      send_data(data.write_to_buffer(".png"), type: "image/png", disposition: "inline")
    end
  end
end
