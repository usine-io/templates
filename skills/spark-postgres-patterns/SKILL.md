---
name: spark-postgres-patterns
description: Modéliser et manipuler la base métier `spark` (Postgres) d'un site Spark — migrations SQL en spark_owner, rôles app_rw/app_ro, node Postgres de n8n (paramètres, upsert, lots, transactions), pagination et volumétrie. Use when creating or changing a table, writing a migration, building an n8n workflow that reads/writes Postgres, importing data, or debugging "la requête ne renvoie rien sans erreur", des paramètres décalés, une requête lente ou un statement_timeout.
metadata:
  spark:
    layer: data
    arch: "Caddy → n8n (pseudo-API) → Postgres (base spark)"
---

# Spark — patterns Postgres

> La couche data d'un site : la base `spark` dans le Postgres de la stack. Le schéma change par **migration**,
> les données passent par **n8n** avec des credentials à droits réduits. Voir aussi `spark-n8n-pseudo-api`
> (assemblage des endpoints) et `spark-poc-method` (source de vérité).

## Rôles : qui fait quoi

| Rôle | Droits | Utilisé par |
|---|---|---|
| `spark_owner` | propriétaire de la base : `CREATE`, `ALTER`, `DROP` | les migrations (`bin/spark sql sql/NNN-*.sql`) |
| `app_rw` | `SELECT`, `INSERT`, `UPDATE`, `DELETE`, aucun DDL, `statement_timeout` | credential n8n `spark-app-rw` |
| `app_ro` | `SELECT`, `statement_timeout` | credential n8n `spark-app-ro`, `bin/spark sql-ro` |
| `postgres` | superutilisateur | **jamais** pour une application ou un workflow |

Les tables, vues et séquences créées par `spark_owner` dans le schéma `public` sont accordées automatiquement à
`app_rw` / `app_ro` (default privileges). **Un schéma ajouté** demande ses propres `GRANT` et
`ALTER DEFAULT PRIVILEGES` dans la même migration.

## Migrations

- Un fichier par changement : `sql/NNN-description.sql` (NNN sur 3 chiffres, croissant), versionné dans le
  dossier projet, appliqué par `bin/spark sql sql/NNN-description.sql` (une transaction, arrêt à la 1ʳᵉ erreur).
- **Rejouable sans effet** : `CREATE TABLE IF NOT EXISTS`, `ADD COLUMN IF NOT EXISTS`, `CREATE INDEX IF NOT
  EXISTS`, `INSERT … ON CONFLICT DO NOTHING` pour les données de référence.
- **Jamais modifiée une fois appliquée** : on corrige par une nouvelle migration.
- Une table de suivi simple suffit si besoin : `CREATE TABLE IF NOT EXISTS schema_migrations (version text
  PRIMARY KEY, appliquee timestamptz DEFAULT now())`, la migration finit par son `INSERT … ON CONFLICT DO NOTHING`.
- Avant une migration destructive sur un site en prod : sauvegarde récente vérifiée (le serveur en fait toutes
  les 6 h) et migration inverse écrite.

## Modèle

- Clé `id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY` (ou `serial`) ; **vraies clés étrangères**
  (`REFERENCES … ON DELETE RESTRICT` par défaut), contraintes `NOT NULL` et `CHECK` plutôt que des contrôles
  dans n8n.
- **Unicité métier = contrainte `UNIQUE`** (référence externe, e-mail…) : c'est elle qui rend un import ou un
  webhook rejouable (`ON CONFLICT`).
- Horodatages en `timestamptz` (`DEFAULT now()`) ; n8n affiche dans le fuseau du site (`SPARK_TZ`).
- Une **vue** pour chaque lecture composée dont un écran a besoin (jointures, libellés) : le workflow fait
  `SELECT … FROM vue WHERE …`, la logique reste en SQL, versionnée.
- Données venues d'un système métier : garder sa référence (`ref_externe text UNIQUE`) et la date de synchro ;
  la base `spark` est un staging, le système métier reste la source de vérité.

## Node Postgres de n8n

- Credential `spark-app-rw` (écriture) ou `spark-app-ro` (lecture) ; opération **Execute Query** avec
  paramètres : requête `… WHERE id = $1 AND statut = $2`, option *Query Parameters* =
  `={{ [$json.id, $json.statut] }}` (**un tableau** : la forme chaîne se découpe aux virgules et décale les
  valeurs). Jamais de valeur concaténée dans le texte SQL.
- **Upsert** : `INSERT … ON CONFLICT (ref_externe) DO UPDATE SET … RETURNING id` — pas de « chercher puis
  insérer » (course entre deux exécutions).
- **Zéro ligne = zéro item** : la branche s'arrête sans erreur. Si l'absence est normale, activer *Always Output
  Data* et tester le cas vide.
- **Une exécution par item** : pour N items, préférer une seule requête sur un tableau :
  `INSERT INTO t (a, b) SELECT * FROM unnest($1::text[], $2::int[])` ou `WHERE id = ANY($1::bigint[])`, avec un
  node Code qui prépare les tableaux.
- **Plusieurs écritures liées** : une seule requête (CTE `WITH … INSERT … RETURNING`) ou l'option de lot en
  *transaction* du node ; jamais une suite de nodes qui laisse un état partiel en cas d'échec au milieu.
- Types : `bigint` et `numeric` reviennent en **chaînes** dans n8n ; convertir explicitement côté Code ou caster
  en SQL (`::int`, `::float8`) quand la valeur reste petite.
- `RETURNING` sur chaque écriture : le workflow répond avec ce qui a été écrit, pas avec ce qu'il a envoyé.

## Lecture et volumétrie

- **Pagination par clé** (`WHERE id > $1 ORDER BY id LIMIT 100`) plutôt qu'`OFFSET` sur une grosse table ; un
  endpoint liste a toujours une limite et la renvoie.
- Index sur chaque colonne filtrée ou jointe par un écran ; vérifier avec `EXPLAIN` (`bin/spark sql-ro
  "EXPLAIN ANALYZE …"`) dès qu'une liste dépasse quelques milliers de lignes.
- Le `statement_timeout` des rôles applicatifs est un garde-fou : une requête qui le touche se corrige (index,
  pagination), on ne relève pas le délai.

## Imports

- Valider le mapping colonnes → champs sur un échantillon avant la boucle.
- Résoudre les clés étrangères **par la référence métier** (jointure sur `ref_externe`), pas par des `id`
  internes copiés d'un export.
- Import = table de chargement (`_import_xxx`) puis `INSERT … SELECT … ON CONFLICT` en une requête : rejouable,
  et rien de partiel si une ligne est invalide.
- Rebuild > patch : un jeu de test incohérent se recrée (`TRUNCATE` + seed idempotent) plutôt que de le réparer
  ligne à ligne.

## Diagnostic rapide

| Symptôme | Cause probable |
|---|---|
| Le webhook répond vide, aucune erreur | requête sans résultat → zéro item (*Always Output Data*) |
| Valeurs décalées, `invalid input syntax` sur un nombre | paramètres en chaîne découpée aux virgules → tableau |
| `permission denied for table` | credential `spark-app-ro` sur une écriture, ou table créée hors `public` / par un autre rôle |
| `must be owner of table` dans un workflow | DDL lancé avec `spark-app-rw` → migration en `spark_owner` |
| `canceling statement due to statement timeout` | index manquant, `OFFSET` profond, `SELECT *` sur une grosse table |
| Doublons après un rejeu | pas de contrainte `UNIQUE` sur la référence métier → migration + `ON CONFLICT` |
