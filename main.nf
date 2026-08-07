#!/usr/bin/env nextflow
nextflow.enable.dsl=2

include { treed_mask } from './modules/forestMask/treed-mask.nf'
include { beetle } from './modules/disturbances/beetle.nf'
include { spline_coefficients} from './modules/common/spline-coefficients.nf'
//include { tree_species_unmixing } from './modules/treeSpecies/tree-species.nf'

workflow {

    aoi = Channel.fromPath(params.aoi)
    //datacube_definition = Channel.fromPath( params.datacube + '/datacube-definition.prj' )

    //returns a list of coefficients for tiles
    spline = spline_coefficients()
/*
// forest structure models
    //Assuming Forest Structure Models are time agnostic and already exist
    gap_model = Channel.fromPath(params.forestModel.canopyGap)
    height_model = Channel.fromPath(params.forestModel.heightModel)

    prediction_gap  = predict_canopy_gap(spline, gap_model, params.datacube)
    prediction_h    = predict_height(spline, height_model, params.datacube)
*/
/*
// Other wall to wall calculations
    mask = treed_mask()
    tree_species = tree_species_unmixing()
    forest = forest_structure()
*/
*/
// Consistency
    consistency_res = consistency_review(mask,tree_species,forest)
*/  
    /*
        Publication will be done in a separate process due publishDir asynchronicity
    */
}