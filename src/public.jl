# Names to use with the package prefix, such as `MT.table`. Julia 1.10 cannot parse `public`, so
# this file is only included from 1.11 on.
public table, rawtable, read_tables, table_source_map, tableinfo
public ActuarialTable, UltimateTable, SelectUltimateTable, DecrementTable, DataTable, ImprovementScale, TableSet
public TableInfo, TableAxis, ProbabilityBasis, TimeBasis, LabelCoverage, SOASource, Derivation, RawTable
public axislabels, rawvalues, locate, rates, covered_through
public improve, cohort, lives_to_rates, survival_decrement
public dukes_macdonald1, dukes_macdonald2, dukes_macdonald3
public ParametricMortality, μ
public Gompertz2, Makeham2, InverseGompertz, GammaGompertz, Beard, MakehamBeard, Kannisto, KannistoMakeham
public Weibull, InverseWeibull, Carriere1, Carriere2
public HeligmanPollard, HeligmanPollard2, HeligmanPollard3, HeligmanPollard4, Kostaki
public Opperman, Thiele, Wittstein, Perks, VanderMaen, VanderMaen2, StrehlerMildvan, Quadratic, Siler
public RogersPlanck, Martinelle
