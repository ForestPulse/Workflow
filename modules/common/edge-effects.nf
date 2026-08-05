process expand {
    label 'gdal_something'

    input:
    tuple val(id), path(dwd_tht), path(datacube)

    output:
    tuple val(id), path("${id}/${id}_${params.year}.csv")


    //make vrt with all tiles, but then trim an area going from gdal info
    script:
    """
    python make_csv --DWD_dc_folder ${dwd_tht} \
                    --year ${params.year} \
                    --tile ${id} \
                    --dc_folder ${datacube} \
                    --output_csv_folder "${id}/"
    """
}

process crop {
    label 'gdal_something'

    input:
    tuple val(id), path(dwd_tht), path(datacube)

    output:
    tuple val(id), path("${id}/${id}_${params.year}.csv")

    script:
    """
    python make_csv --DWD_dc_folder ${dwd_tht} \
                    --year ${params.year} \
                    --tile ${id} \
                    --dc_folder ${datacube} \
                    --output_csv_folder "${id}/"
    """
}

process buildVRT {
    input:
    tuple val(product), path(tiles)

    output:
    tuple val(product), path("${product}.vrt")

    script:
    """
    gdalbuildvrt ${product}.vrt ${tiles.join(' ')}
    """
}

process EXPAND_TILE {
    tag "${tile_id}_${product}"

    container "my-gdal-minimal:latest"

    input:
    tuple val(tile_id), val(product), path(tile)
    path vrt
    val margin_px

    output:
    tuple val(tile_id), val(product), path("${tile_id}_${product}_expanded.tif"), val(ulx), val(uly), val(lrx), val(lry)

    script:
    """
    gdalinfo -json ${tile} > info.json

    ulx=$(jq '.cornerCoordinates.upperLeft[0]' info.json)
    uly=$(jq '.cornerCoordinates.upperLeft[1]' info.json)
    lrx=$(jq '.cornerCoordinates.lowerRight[0]' info.json)
    lry=$(jq '.cornerCoordinates.lowerRight[1]' info.json)

    px=$(jq '.geoTransform[1]' info.json)
    py=$(jq '.geoTransform[5]' info.json)

    # --- Expand bbox ---
    exp_ulx=$(echo "$ulx - $px * ${margin_px}" | bc)
    exp_uly=$(echo "$uly - $py * ${margin_px}" | bc)
    exp_lrx=$(echo "$lrx + $px * ${margin_px}" | bc)
    exp_lry=$(echo "$lry + $py * ${margin_px}" | bc)

    # --- Extract expanded window ---
    gdal_translate \
        --config GDAL_NUM_THREADS ALL_CPUS \
        -projwin $exp_ulx $exp_uly $exp_lrx $exp_lry \
        ${vrt} ${tile_id}_${product}_expanded.tif
    """
}

process getBBox {
    tag "${tile_id}"

    input:
    tuple val(tile_id), val(product), path(tile)

    output:
    tuple val(tile_id), val(product), path(tile),
          val(ulx), val(uly), val(lrx), val(lry),
          val(px), val(py)

    script:
    """
    gdalinfo -json ${tile} > info.json

    ulx=$(jq '.cornerCoordinates.upperLeft[0]' info.json)
    uly=$(jq '.cornerCoordinates.upperLeft[1]' info.json)
    lrx=$(jq '.cornerCoordinates.lowerRight[0]' info.json)
    lry=$(jq '.cornerCoordinates.lowerRight[1]' info.json)

    px=$(jq '.geoTransform[1]' info.json)
    py=$(jq '.geoTransform[5]' info.json)

    echo "$ulx $uly $lrx $lry $px $py" > /dev/null
    """
}

process EXTRACT_WITH_MARGIN {
    tag "${tile.baseName}"

    input:
    path vrt
    path tile
    val margin_px

    output:
    tuple path("expanded.tif"), path(tile)

    script:
    """
    # Get tile bbox (in georef coords)
    eval $(gdalinfo ${tile} | awk '
        /Upper Left/ {gsub(/[(),]/,""); ulx=$3; uly=$4}
        /Lower Right/ {gsub(/[(),]/,""); lrx=$3; lry=$4}
        END {print "ulx="ulx"; uly="uly"; lrx="lrx"; lry="lry}
    ')

    # Get pixel size
    eval $(gdalinfo ${tile} | awk '
        /Pixel Size/ {gsub(/[(),]/,""); print "px="$3"; py="$4}
    ')

    # Expand bbox by margin (convert px → georef units)
    exp_ulx=$(echo "$ulx - $px * ${margin_px}" | bc)
    exp_uly=$(echo "$uly - $py * ${margin_px}" | bc)
    exp_lrx=$(echo "$lrx + $px * ${margin_px}" | bc)
    exp_lry=$(echo "$lry + $py * ${margin_px}" | bc)

    gdal_translate \
        -projwin $exp_ulx $exp_uly $exp_lrx $exp_lry \
        ${vrt} expanded.tif
    """
}
/*
process RUN_ALGORITHM {
    tag "${tile.baseName}"

    input:
    tuple path(expanded), path(tile)

    output:
    tuple path("processed.tif"), path(tile)

    script:
    """
    # Replace with your real algorithm
    cp ${expanded} processed.tif
    """
}
*/
process CROP_TO_ORIGINAL {
    tag "${tile.baseName}"

    input:
    tuple path(processed), path(tile)
    val margin_px

    output:
    path "${tile.baseName}_final.tif"

    script:
    """
    width=$(gdalinfo ${tile} | awk '/Size is/ {print $3}' | tr -d ',')
    height=$(gdalinfo ${tile} | awk '/Size is/ {print $4}')

    gdal_translate \
        -srcwin ${margin_px} ${margin_px} \
                  $(($width - 2*margin_px)) \
                  $(($height - 2*margin_px)) \
        ${processed} ${tile.baseName}_final.tif
    """
}

workflow EDGE_SAFE_TILE_PROCESS {

    take:
    tiles
    margin_px

    main:

    BUILD_GLOBAL_VRT(tiles)

    expanded = EXTRACT_WITH_MARGIN(
        BUILD_GLOBAL_VRT.out,
        tiles,
        margin_px
    )

    processed = RUN_ALGORITHM(expanded)

    result = CROP_TO_ORIGINAL(processed, margin_px)

    emit:
    result
}