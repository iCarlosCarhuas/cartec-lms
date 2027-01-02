-- Búsqueda más precisa (sin extensiones ni IA):
-- * Una palabra con números (un código CAR-2027-0007, un DNI, un teléfono)
--   tiene que aparecer tal cual.
-- * Para las letras se perdona un error de tipeo por palabra (dos si la
--   palabra tiene 8 letras o más), medido como distancia de edición
--   (Levenshtein), y también el comienzo de una palabra ("cinem" →
--   "Cinemática"). El parecido por trigramas confundía palabras distintas
--   que comparten el final ("cinematica" con "matematica").
create function private.distancia(a text, b text) returns integer
  language plpgsql immutable parallel safe set search_path = ''
as $$
declare
  la int := length(a); lb int := length(b);
  previa int[]; actual int[];
  i int; j int; costo int;
begin
  if la = 0 then return lb; end if;
  if lb = 0 then return la; end if;
  if abs(la - lb) > 2 then return abs(la - lb); end if;
  previa := array(select generate_series(0, lb));
  for i in 1..la loop
    actual := array[i];
    for j in 1..lb loop
      costo := case when substr(a, i, 1) = substr(b, j, 1) then 0 else 1 end;
      actual := actual || least(actual[j] + 1, previa[j + 1] + 1, previa[j] + costo);
    end loop;
    previa := actual;
  end loop;
  return previa[lb + 1];
end $$;
revoke all on function private.distancia(text, text) from public;
grant execute on function private.distancia(text, text) to authenticated;

create or replace function private.coincide(p_donde text, p_busca text) returns boolean
  language sql immutable parallel safe set search_path = ''
as $$
  select btrim(coalesce(p_busca, '')) = ''
      or not exists (
           select 1 from regexp_split_to_table(private.normal(btrim(p_busca)), '\s+') w
           where w <> '' and strpos(private.normal(p_donde), w) = 0
             and (w ~ '[0-9]' or length(w) < 4
                  or not exists (
                       select 1 from regexp_split_to_table(private.normal(p_donde), '[^a-z0-9@._-]+') t
                        where t <> ''
                          and least(private.distancia(t, w), private.distancia(left(t, length(w)), w))
                              <= case when length(w) >= 8 then 2 else 1 end)))
$$;
