-- Shared SQL macros for the dimension models (no table is created here).
--
-- slug(text): a stable lower-case key from a name. Accents are stripped and
-- anything that isn't a letter or digit becomes one underscore, so
-- 'Rafael Câmara' and 'Rafael Camara' both give 'rafael_camara', and
-- 'Haas F1 Team' gives 'haas_f1_team'.

CREATE OR REPLACE MACRO slug(t) AS
    trim(regexp_replace(lower(strip_accents(t)), '[^a-z0-9]+', '_', 'g'), '_');
