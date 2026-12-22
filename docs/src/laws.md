# Mortality law reference

```@meta
CurrentModule = MortalityTables
```

Use the constructor names below with the package prefix, for example `MT.Gompertz2(mu=88, sigma=9.5)`. See [Parametric mortality](ParametricMortalityModels.md) for a worked example and the [API reference](Reference.md#Continuous-mortality-laws) for `hazard` and `cumhazard`.

## Gompertz, Makeham and related laws

```@docs
Gompertz
Makeham
Gompertz2
Makeham2
InverseGompertz
GammaGompertz
Beard
MakehamBeard
Kannisto
KannistoMakeham
```

## Weibull laws and Carrière mixtures

```@docs
Weibull
InverseWeibull
Carriere1
Carriere2
```

## Heligman–Pollard and related models

```@docs
HeligmanPollard
HeligmanPollard2
HeligmanPollard3
HeligmanPollard4
Kostaki
```

## Other mortality laws

```@docs
Opperman
Thiele
Wittstein
Perks
VanderMaen
VanderMaen2
StrehlerMildvan
Quadratic
Siler
RogersPlanck
Martinelle
```
