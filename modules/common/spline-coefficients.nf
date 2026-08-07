#!/usr/bin/env nextflow
nextflow.enable.dsl=2

/*
    THERMAL TIME SPLINE COEFFICIENTS
    uses 2 different repositories, one to gather data into tiles
    the other to process them into spline coefficients for other AP
     (based on https://github.com/ForestPulse/splinecoefs)
*/

// We are retrieving current year + 2 previous ones at a higher level
// Data is retrieved Germany-wide without the need for an AOI
// list of tiles is located inside the src directory in the image
process gather_DWD {
    label 'thermal_time'

    input:
    tuple val(year)

    output:
    tuple val(year), path("DWD_calculate/${year}/")

    script:
    """
    ext01_download_DWD_data.sh ${year} "DWD_calculate" ${params.thermal_time.base_url}
    """
}

//processes big file -> returns 365 files (one per DoY)
process calculate_thermal_time {
    label 'thermal_time'

    input:
    tuple val(year), path(dwd_yearlies)

    output:
    path("*.tif")

    script:
    """
    python 1_calculate_thermal_time --o DWD_calculate --year ${year}
    """
}

// 365 proccesses -> 365 * n (tiles in aoi)
process warp_to_tiles {
    label 'thermal_time' //This process can be parallelized for each "day of year"

    input:
    tuple path(dayfile)

    output:
    path("forcetiles_day_*.tif")

    script://still needs to be converted to a single tile item
    """
    2_warp_file_to_tiles.sh
    """
}

/*
sample input
/tile/YYYYMMDD_LEVEL2_SEN2A_XXX.tif, or /tile/YYYYMMDD_DWD.tif

.../dc/deu/ard/X0054_Y0053/20210721_LEVEL2_SEN2A_BOA.tif,
.../dc/deu/ard/X0054_Y0053/20210721_LEVEL2_SEN2A_QAI.tif,
.../DWD_dc/X0054_Y0053/20210721_DWD.tif

for ease, use make_csv.py from previous repo

output:
.../Thermal_spline_coefs_c/${TILE}/coefs_one_year.tif

Channel.(from ${params.year -2}..${params.year})
// id.combine(${params.dwd_tht_source}).combine(${params.datacube})
 */

workflow spline_coefficients {
    take:
    aoi_ids
    DWD_data
    mask

    main:
    yearly_recollection = channel.of(params.year-2 .. params.year)
    | gather_DWD
    | calculate_thermal_time 

    tiles = yearly_recollection
    | combine(params.spline.tilelist)
    | warp_file_to_tiles

    spline_coefs = tiles | combine(params.aoi)
    | thermal_spline_coefs

    emit:
    spline_coefs
}


// csv file fed into spline coefficients using current and last 2 years as input
// dwd_tht is a folder...
process make_input_table {
    label 'spline_coefficients' //can be a regular alpine + python + script
    // or put it inside the spline_coefficients image already
    // (and make a single process instead of branching)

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


process spline_coefficients {
    label 'spline_coefficients'

    input:
    tuple val(id), path(input_csv_table), path(mask) //mask is a single tile

    output:
    path("${id}_spline.tif")

    script:
    """
    splinecoefs -j ${params.max_cpus} \
                -i ${input_csv_table} \
                -x ${mask} \
                -o "${id}_spline.tif" \
                -k ${params.spline.order} \
                -c ${params.spline.control_points} \
                -l ${params.spline.lambda} \
                -w ${params.spline.weight} \
                -y ${params.year} \
                -r ${params.spline.red_band} \
                -n ${params.spline.nir_band}
    """
}