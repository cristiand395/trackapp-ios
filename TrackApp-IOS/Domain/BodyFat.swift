//
//  BodyFat.swift
//  TrackApp-IOS
//
//  %Grasa por antropometría (método Navy / Hodgdon-Beckett, cm) como segunda
//  opinión independiente de la bioimpedancia de la báscula, que es ruidosa. Cruzar
//  ambas señales da un %grasa de trabajo más robusto — y de él dependen la masa
//  magra, el BMR, la proteína objetivo y la lectura de composición.
//

import Foundation

enum BodyFat {
    /// Navy (hombres), medidas en cm. nil si faltan datos o son incoherentes.
    static func navyMale(waistCm: Double?, neckCm: Double?, heightCm: Double?) -> Double? {
        guard let w = waistCm, let n = neckCm, let h = heightCm,
              w > n, n > 0, h > 0 else { return nil }
        let denom = 1.0324 - 0.19077 * log10(w - n) + 0.15456 * log10(h)
        guard denom > 0 else { return nil }
        let bf = 495.0 / denom - 450.0
        guard bf.isFinite, bf > 2, bf < 60 else { return nil }
        return (bf * 10).rounded() / 10
    }

    /// %Grasa "de trabajo": media de BIA y Navy cuando existen ambos (más robusto);
    /// si solo hay uno, usa ese.
    static func blended(bia: Double?, navy: Double?) -> Double? {
        switch (bia, navy) {
        case let (b?, n?): return ((b + n) / 2 * 10).rounded() / 10
        case let (b?, nil): return b
        case let (nil, n?): return n
        default: return nil
        }
    }
}
