repos <- c("https://predictiveecology.r-universe.dev", getOption("repos"))
options(repos = repos)
if (!require("pak")) install.packages("pak")
pak::pak(c("Require", "SpaDES.project"), ask = FALSE)

library(SpaDES.project)

projPath <- "~/SpaDES_book/RSF_forecastFS"

out <- setupProject(
  Restart = TRUE, # use this to restart your Rstudio session in its own project
  useGit = "eliotmcintire",   # optional: clone modules as git repos under your account
  paths = list(projectPath = projPath),
  options = list(
    # We host several files on both GoogleDrive and Compute Canada. This redirects the GoogleDrive
    #   file requests to Compute Canada so we don't need to log in to GoogleDrive
    reproducible.urlRemap =
      "https://object-arbutus.cloud.computecanada.ca/predictiveecology/SCANFI_v2/SCANFI_v2_files_on_arbutus.csv",
    # a shared cloud cache folder, so a whole team can re-use cached results
    reproducible.cloudFolderID =
      "https://drive.google.com/drive/folders/199oEp-TVaCyacwqS4PPf3XWMbhPe4YBN?usp=share_link"
  ),
  modules = c(
    # forest simulation
    "PredictiveEcology/Biomass_borealDataPrep@development",
    "PredictiveEcology/Biomass_core@development",
    "PredictiveEcology/Biomass_regeneration@master",
    # fire simulation -- several modules in one git repository

    file.path("PredictiveEcology",
              paste0(
                c(paste0("fireSense_",
                     c("dataPrepFit", "dataPrepPredict",
                       "ignitionFit", "ignitionPredict",
                       "spreadFit", "spreadPredict")),
              "fireSense"),
              "@development")),

    # file.path("PredictiveEcology/scfm@development/modules",
    #           c("scfmDataPrep", "scfmIgnition", "scfmEscape",
    #             "scfmSpread", "scfmDiagnostics")),
    # RSF forecasting
    "JWTurn/RSFpredict@main"
  ),
  params = list(
    .globals = list(
      .plots = "png",
      .studyAreaName = "dehchoN",
      .useCache = c(".inputObjects", "init"),
      dataYear = 2020,        # start year for predicted forest growth
      sppEquivCol = "LandR"
    ),
    scfmDataPrep = list(
      targetN = 2000,         # keep low for a demo; 4000 is better for real estimates
      .useParallelFireRegimePolys = FALSE,
      .useCloud = TRUE
    ),
    Biomass_borealDataPrep = list(
      .useCloud = TRUE
    ),
    RSFpredict = list(
      simulationProcess = "dynamic"
    )
  ),
  packages = c("RCurl", "XML", "snow", "googledrive", "httr2", "terra",
               "gert", "remotes", # "glmmTMB",
               "PredictiveEcology/reproducible@development",
               "PredictiveEcology/LandR@development (>=1.2.0.9002)",
               "PredictiveEcology/SpaDES.core@development"),
  times = list(start = 2020, end = 2075),

  # ----- inputs pulled with prepInputs (see the prepInputs chapter) -----

  # the previously-fitted RSF model object -- used in RSFpredict.R
  model = reproducible::prepInputs(
    url = "https://drive.google.com/file/d/1ILE0WmePubjHiwynSjV_EyetnUhuQIJU/view?usp=share_link",
    fun = "readRDS",
    destinationPath = "inputs"),

  studyArea = reproducible::prepInputs(
    url = "https://drive.google.com/file/d/1ma5qRk2NNidLhrQoiLIzd7W5ogeTaH5-/view?usp=share_link",
    fun = "terra::vect",
    destinationPath = "inputs"),

  # buffer the study area to avoid edge effects in the simulation
  studyArea_biomassParam = terra::buffer(studyArea, 10000),  # -- used in Biomass_borealDataPrep
  studyAreaCalibration = studyArea_biomassParam,             # -- used in scfmDataPrep

  # the land cover the RSF covariates were originally extracted from -- used in RSFpredict.R
  modelLand = reproducible::prepInputs(
    url = "https://drive.google.com/file/d/1LeYrZBKrEPq6jSIP1SWM-grfINTeQjvn/view?usp=share_link",
    fun = "terra::rast",
    destinationPath = "inputs"),

  # ----- raster templates derived from the inputs -----

  # finer than the final RSF resolution, so we can later compute proportions
  rasterToMatch_biomassParam = {
    rtml <- terra::disagg(modelLand[[1]], fact = 2)
    rtml[] <- 1
    terra::mask(rtml, studyArea_biomassParam)
  },
  rasterToMatchCalibration = rasterToMatch_biomassParam,
  rasterToMatch = {
    reproducible::postProcess(rasterToMatch_biomassParam, cropTo = studyArea, maskTo = studyArea)
  },

  # start with the historic fire history so scfm has a realistic time-since-fire
  timeSinceFire = {
    rsts <- reproducible::prepInputs(
      url = "https://drive.google.com/file/d/1D6_Zc-xOttWzTOqasXh6KpGTaXYZ5OMA/view?usp=share_link",
      fun = "terra::rast",
      destinationPath = "inputs")
    tsf <- reproducible::postProcess(rsts$timeSinceFire, to = rasterToMatch)
    tsf <- terra::subst(tsf, 122, NA)   # scfm needs non-forest as NA
    tsf
  }# ,

  # # species equivalencies needed by the Biomass_* modules
  # sppEquiv = {
  #   speciesInStudy <- LandR::speciesInStudyArea(studyArea_biomassParam, dPath = paths$inputPath)
  #   species <- LandR::equivalentName(speciesInStudy$speciesList,
  #                                    df = LandR::sppEquivalencies_CA, "LandR")
  #   sppEquiv <- LandR::sppEquivalencies_CA[LandR %in% species]
  #   sppEquiv <- sppEquiv[KNN != "" & LANDIS_traits != ""]
  #   sppEquiv
  # }
)

options(reproducible.showSimilar = TRUE)
results <- SpaDES.core::simInitAndSpades2(out)
