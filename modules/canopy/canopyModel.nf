process predict {
    label 'canopy_model'
    label 'intensive'

    input:
    //spline_root is a product, needs to be carried over from upstream
    tuple val(id), val(product), path(model), path(spline_root)

    output:
    //keeping filename hardcoded matching repository
    tuple val(id), path("results/${id}/${params.year}_${product}.tif")

    script:
    """
    python predict --spline_root ${spline_root} \
                    --use_s1 False \
                    --output_root results \
                    --output_template "{year}_${product}.tif" \
                    --years [{params.year}] \
                    --model ${model} \
                    --tile_list_file ${params.canopy.tile_list_allow} 
    """
}