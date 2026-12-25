/*
    Online shop (shop.mizarafancy.com) — read side.
    A product is visible online when: active, "Sell in the online shop" ticked, at least one active variant,
    and its category (if any) is active and shown online.  -> dbo.vw_ShopProducts
    API    : StoreController (anonymous, /api/Store/) -> IStore -> StoreRepository
    Needs  : create_products.sql
    Safe to re-run. Run as UTF-8 (sqlcmd -I -f 65001).
*/
SET NOCOUNT ON;
GO

/* One row per visible product, with the card data (price of the variant shown first, photos, totals). */
CREATE OR ALTER VIEW dbo.vw_ShopProducts
AS
SELECT p.pr_id, p.pr_code, p.pr_name, p.pr_slug, p.pr_short_desc, p.pr_tags,
       p.pr_category, c.cat_slug AS pr_category_slug, c.cat_name AS pr_category_name,
       p.pr_brand,
       CASE WHEN m.ma_active_yn = 'Y' THEN m.ma_name END AS pr_brand_name,
       CASE WHEN m.ma_active_yn = 'Y' THEN m.ma_slug END AS pr_brand_slug,
       p.pr_featured_yn, p.pr_new_arrival_yn, p.pr_anti_tarnish_yn, p.pr_cod_yn, p.pr_return_days, p.pr_cre_date,
       d.pv_id AS pr_variant, d.pv_price AS pr_price, d.pv_mrp AS pr_mrp,
       a.min_price AS pr_min_price, a.max_price AS pr_max_price, a.variant_count AS pr_variant_count, a.stock AS pr_stock,
       i1.pi_file AS pr_image, i2.pi_file AS pr_image2, i1.pi_credit AS pr_image_credit
FROM dbo.Products p
LEFT JOIN dbo.Categories c ON c.cat_id = p.pr_category
LEFT JOIN dbo.Make m ON m.ma_id = p.pr_brand
CROSS APPLY (
    SELECT COUNT(*) AS variant_count, MIN(pv_price) AS min_price, MAX(pv_price) AS max_price,
           ISNULL(SUM(CASE WHEN pv_stock > 0 THEN pv_stock ELSE 0 END), 0) AS stock
    FROM dbo.ProductVariants WHERE pv_product = p.pr_id AND pv_active_yn = 'Y'
) a
OUTER APPLY (   -- variant shown on the card: in stock first, then the default one, then the cheapest
    SELECT TOP 1 pv_id, pv_price, pv_mrp FROM dbo.ProductVariants
    WHERE pv_product = p.pr_id AND pv_active_yn = 'Y'
    ORDER BY CASE WHEN pv_stock > 0 THEN 0 ELSE 1 END, CASE WHEN pv_is_default_yn = 'Y' THEN 0 ELSE 1 END, pv_price, pv_sort, pv_id
) d
OUTER APPLY (SELECT TOP 1 pi_file, pi_credit FROM dbo.ProductImages WHERE pi_product = p.pr_id ORDER BY pi_sort, pi_id) i1
OUTER APPLY (SELECT pi_file FROM dbo.ProductImages WHERE pi_product = p.pr_id ORDER BY pi_sort, pi_id OFFSET 1 ROWS FETCH NEXT 1 ROWS ONLY) i2
WHERE p.pr_active_yn = 'Y' AND p.pr_show_online_yn = 'Y' AND a.variant_count > 0
  AND (p.pr_category IS NULL OR (c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y'));
GO

/* Category tree for menus / drill-down: online + active categories, with the number of visible products in each subtree. */
CREATE OR ALTER PROCEDURE dbo.shopGetCategories
AS
BEGIN
    SET NOCOUNT ON;
    ;WITH tree AS (
        SELECT c.cat_id, 0 AS lvl, CAST(c.cat_name AS NVARCHAR(1000)) AS cat_path,
               CAST(RIGHT('00000' + CAST(c.cat_sort AS VARCHAR(10)), 6) + '|' + CAST(c.cat_name AS NVARCHAR(100)) AS NVARCHAR(2000)) AS sort_key
        FROM dbo.Categories c
        WHERE c.cat_parent IS NULL AND c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y'
        UNION ALL
        SELECT c.cat_id, t.lvl + 1, CAST(t.cat_path + N' › ' + c.cat_name AS NVARCHAR(1000)),
               CAST(t.sort_key + '/' + RIGHT('00000' + CAST(c.cat_sort AS VARCHAR(10)), 6) + '|' + c.cat_name AS NVARCHAR(2000))
        FROM dbo.Categories c JOIN tree t ON c.cat_parent = t.cat_id
        WHERE c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y'
    ), sub AS (
        SELECT cat_id AS root, cat_id FROM tree
        UNION ALL
        SELECT s.root, c.cat_id FROM sub s JOIN dbo.Categories c ON c.cat_parent = s.cat_id
        WHERE c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y'
    ), cnt AS (
        SELECT s.root, COUNT(DISTINCT v.pr_id) AS n FROM sub s JOIN dbo.vw_ShopProducts v ON v.pr_category = s.cat_id GROUP BY s.root
    )
    SELECT c.cat_id, c.cat_name, c.cat_slug, c.cat_parent, c.cat_description, c.cat_image, c.cat_icon,
           t.lvl AS cat_level, t.cat_path, ISNULL(n.n, 0) AS cat_product_count
    FROM tree t
    JOIN dbo.Categories c ON c.cat_id = t.cat_id
    LEFT JOIN cnt n ON n.root = t.cat_id
    ORDER BY t.sort_key
    OPTION (MAXRECURSION 50);
END;
GO

/* Brands that have visible products. */
CREATE OR ALTER PROCEDURE dbo.shopGetBrands
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.ma_name, m.ma_slug, m.ma_logo, m.ma_description, COUNT(*) AS ma_product_count
    FROM dbo.vw_ShopProducts v
    JOIN dbo.Make m ON m.ma_id = v.pr_brand
    WHERE m.ma_active_yn = 'Y' AND m.ma_show_online_yn = 'Y'
    GROUP BY m.ma_name, m.ma_slug, m.ma_logo, m.ma_description, m.ma_sort
    ORDER BY m.ma_sort, m.ma_name;
END;
GO

/*
  Product listing with filters. Result sets:
    1 meta (total, price range, category), 2 items (one page), 3 breadcrumb, 4 sub-categories (or siblings),
    5 brand facets, 6 attribute-value facets.
  @category = category slug (includes its sub-categories) · @q = search words (all must match)
  @brands = brand slugs, comma separated · @values = av_ids (OR within one attribute, AND across attributes)
  @flag = '' / featured / new / sale · @sort = '' (recommended) / new / price_asc / price_desc / name
  Facets are counted over category + search + flag, before the other filters.
*/
CREATE OR ALTER PROCEDURE dbo.shopGetProducts
    @category VARCHAR(150) = '', @q NVARCHAR(100) = '', @brands VARCHAR(1000) = '', @values VARCHAR(1000) = '',
    @min DECIMAL(14,2) = NULL, @max DECIMAL(14,2) = NULL, @in_stock CHAR(1) = 'N', @flag VARCHAR(10) = '',
    @sort VARCHAR(20) = '', @page INT = 1, @size INT = 24
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@page, 0) < 1 SET @page = 1;
    IF ISNULL(@size, 0) NOT BETWEEN 1 AND 60 SET @size = 24;

    DECLARE @cat INT = NULL;
    IF ISNULL(@category, '') <> ''
    BEGIN
        SELECT @cat = cat_id FROM dbo.Categories WHERE cat_slug = @category AND cat_active_yn = 'Y' AND cat_show_online_yn = 'Y';
        IF @cat IS NULL SET @cat = -1;     -- unknown slug: nothing matches
    END;

    CREATE TABLE #sub (cat_id INT PRIMARY KEY);
    IF @cat > 0
    BEGIN
        ;WITH s AS (SELECT cat_id FROM dbo.Categories WHERE cat_id = @cat
                    UNION ALL
                    SELECT c.cat_id FROM dbo.Categories c JOIN s ON c.cat_parent = s.cat_id
                    WHERE c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y')
        INSERT INTO #sub SELECT DISTINCT cat_id FROM s OPTION (MAXRECURSION 50);
    END;

    -- search words (LIKE wildcards escaped)
    DECLARE @words TABLE (w NVARCHAR(100));
    INSERT INTO @words
    SELECT DISTINCT REPLACE(REPLACE(REPLACE(LTRIM(RTRIM(Item)), '[', '[[]'), '%', '[%]'), '_', '[_]')
    FROM dbo.SplitString(REPLACE(REPLACE(REPLACE(REPLACE(LEFT(ISNULL(@q, ''), 100), ' ', ','), CHAR(13), ','), CHAR(10), ','), CHAR(9), ','))
    WHERE LTRIM(RTRIM(Item)) <> '';

    SELECT v.* INTO #b
    FROM dbo.vw_ShopProducts v
    WHERE (@cat IS NULL OR v.pr_category IN (SELECT cat_id FROM #sub))
      AND (ISNULL(@flag, '') = '' OR (@flag = 'featured' AND v.pr_featured_yn = 'Y') OR (@flag = 'new' AND v.pr_new_arrival_yn = 'Y')
           OR (@flag = 'tarnish' AND v.pr_anti_tarnish_yn = 'Y')
           OR (@flag = 'sale' AND v.pr_mrp > v.pr_price))
      AND NOT EXISTS (
          SELECT 1 FROM @words w
          WHERE CONCAT(v.pr_name, ' ', v.pr_code, ' ', v.pr_tags, ' ', v.pr_short_desc, ' ', v.pr_brand_name, ' ', v.pr_category_name, ' ',
                       (SELECT STRING_AGG(CAST(CONCAT(pv.pv_sku, ' ', pv.pv_barcode, ' ', pv.pv_name) AS NVARCHAR(MAX)), ' ')
                        FROM dbo.ProductVariants pv WHERE pv.pv_product = v.pr_id AND pv.pv_active_yn = 'Y'))
                NOT LIKE N'%' + w.w + N'%');

    -- attribute values of each product (variant options + specs)
    SELECT DISTINCT x.pr_id, x.av_id INTO #pv
    FROM (
        SELECT pv.pv_product AS pr_id, a.pva_value AS av_id
        FROM dbo.ProductVariants pv JOIN dbo.ProductVariantAttributes a ON a.pva_variant = pv.pv_id
        WHERE pv.pv_active_yn = 'Y' AND pv.pv_product IN (SELECT pr_id FROM #b)
        UNION
        SELECT ps_product, ps_value FROM dbo.ProductSpecs WHERE ps_product IN (SELECT pr_id FROM #b)
    ) x;

    DECLARE @vals TABLE (av INT PRIMARY KEY, at INT);
    INSERT INTO @vals
    SELECT DISTINCT av.av_id, av.av_attribute
    FROM dbo.SplitString(ISNULL(@values, '')) s JOIN dbo.AttributeValues av ON av.av_id = TRY_CAST(LTRIM(RTRIM(s.Item)) AS INT);

    DECLARE @br TABLE (ma INT PRIMARY KEY);
    INSERT INTO @br
    SELECT DISTINCT m.ma_id FROM dbo.SplitString(ISNULL(@brands, '')) s JOIN dbo.Make m ON m.ma_slug = LTRIM(RTRIM(s.Item));

    SELECT b.* INTO #f
    FROM #b b
    WHERE (NOT EXISTS (SELECT 1 FROM @br) OR b.pr_brand IN (SELECT ma FROM @br))
      AND NOT EXISTS (SELECT 1 FROM (SELECT DISTINCT at FROM @vals) a
                      WHERE NOT EXISTS (SELECT 1 FROM #pv x JOIN @vals v ON v.av = x.av_id WHERE x.pr_id = b.pr_id AND v.at = a.at))
      AND (@min IS NULL OR b.pr_max_price >= @min)
      AND (@max IS NULL OR b.pr_min_price <= @max)
      AND (ISNULL(@in_stock, 'N') <> 'Y' OR b.pr_stock > 0);

    -- 1 meta
    SELECT (SELECT COUNT(*) FROM #f) AS total, @page AS page, @size AS size,
           (SELECT MIN(pr_min_price) FROM #b) AS price_min, (SELECT MAX(pr_max_price) FROM #b) AS price_max,
           CASE WHEN @cat = -1 THEN 'N' ELSE 'Y' END AS found,
           c.cat_id, c.cat_name, c.cat_slug, c.cat_description, c.cat_image, c.cat_seo_title, c.cat_seo_description
    FROM (SELECT 1 AS x) one
    LEFT JOIN dbo.Categories c ON c.cat_id = @cat;

    -- 2 items
    SELECT pr_id, pr_name, pr_slug, pr_brand_name, pr_category_name, pr_variant, pr_price, pr_mrp, pr_min_price, pr_max_price,
           pr_variant_count, CASE WHEN pr_stock > 0 THEN 'Y' ELSE 'N' END AS pr_in_stock, pr_image, pr_image2, pr_image_credit,
           pr_featured_yn, pr_new_arrival_yn, pr_anti_tarnish_yn
    FROM #f
    ORDER BY
        CASE WHEN ISNULL(@sort, '') IN ('', 'popular') THEN CASE WHEN pr_stock > 0 THEN 0 ELSE 1 END END,
        CASE WHEN ISNULL(@sort, '') IN ('', 'popular') THEN CASE WHEN pr_featured_yn = 'Y' THEN 0 ELSE 1 END END,
        CASE WHEN @sort = 'price_asc' THEN pr_min_price END ASC,
        CASE WHEN @sort = 'price_desc' THEN pr_max_price END DESC,
        CASE WHEN @sort = 'name' THEN pr_name END ASC,
        pr_cre_date DESC, pr_id DESC
    OFFSET (@page - 1) * @size ROWS FETCH NEXT @size ROWS ONLY;

    -- 3 breadcrumb (top level first)
    ;WITH up AS (
        SELECT cat_id, cat_name, cat_slug, cat_parent, 0 AS d FROM dbo.Categories WHERE cat_id = @cat
        UNION ALL
        SELECT c.cat_id, c.cat_name, c.cat_slug, c.cat_parent, u.d + 1 FROM dbo.Categories c JOIN up u ON c.cat_id = u.cat_parent
    )
    SELECT cat_name, cat_slug FROM up ORDER BY d DESC OPTION (MAXRECURSION 50);

    -- 4 drill-down: children of the category (top level when none chosen); a leaf shows its siblings
    DECLARE @parent INT = CASE WHEN @cat > 0 THEN @cat END, @siblings CHAR(1) = 'N';
    IF @cat > 0 AND NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE cat_parent = @cat AND cat_active_yn = 'Y' AND cat_show_online_yn = 'Y')
        SELECT @parent = cat_parent, @siblings = 'Y' FROM dbo.Categories WHERE cat_id = @cat;
    ;WITH kids AS (
        SELECT cat_id, cat_name, cat_slug, cat_image, cat_icon, cat_sort FROM dbo.Categories
        WHERE ((@parent IS NULL AND cat_parent IS NULL) OR cat_parent = @parent) AND cat_active_yn = 'Y' AND cat_show_online_yn = 'Y'
    ), sub AS (
        SELECT cat_id AS root, cat_id FROM kids
        UNION ALL
        SELECT s.root, c.cat_id FROM sub s JOIN dbo.Categories c ON c.cat_parent = s.cat_id WHERE c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y'
    )
    SELECT k.cat_name, k.cat_slug, k.cat_image, k.cat_icon, @siblings AS is_sibling,
           CASE WHEN k.cat_id = @cat THEN 'Y' ELSE 'N' END AS is_current,
           (SELECT COUNT(DISTINCT v.pr_id) FROM sub s JOIN dbo.vw_ShopProducts v ON v.pr_category = s.cat_id WHERE s.root = k.cat_id) AS cat_product_count
    FROM kids k
    ORDER BY k.cat_sort, k.cat_name
    OPTION (MAXRECURSION 50);

    -- 5 brand facets
    SELECT pr_brand_slug AS slug, pr_brand_name AS name, COUNT(*) AS cnt
    FROM #b WHERE pr_brand_slug IS NOT NULL
    GROUP BY pr_brand_slug, pr_brand_name ORDER BY pr_brand_name;

    -- 6 attribute facets (filterable attributes only)
    SELECT a.at_id, a.at_name, a.at_type, v.av_id, v.av_value, v.av_color, COUNT(DISTINCT x.pr_id) AS cnt
    FROM #pv x
    JOIN dbo.AttributeValues v ON v.av_id = x.av_id AND v.av_active_yn = 'Y'
    JOIN dbo.Attributes a ON a.at_id = v.av_attribute AND a.at_active_yn = 'Y' AND a.at_filterable_yn = 'Y'
    GROUP BY a.at_id, a.at_name, a.at_type, a.at_sort, v.av_id, v.av_value, v.av_color, v.av_sort
    ORDER BY a.at_sort, a.at_name, v.av_sort, v.av_value;
END;
GO

/*
  One product page. Result sets: 1 product, 2 variants, 3 options (attribute values used by the variants),
  4 photos, 5 specs, 6 breadcrumb, 7 related products. Empty set 1 = not found / not online.
*/
CREATE OR ALTER PROCEDURE dbo.shopGetProduct @slug VARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @cat INT;
    SELECT @id = pr_id, @cat = pr_category FROM dbo.vw_ShopProducts WHERE pr_slug = @slug;

    -- 1
    SELECT v.*, p.pr_description, p.pr_unit, p.pr_seo_title, p.pr_seo_description
    FROM dbo.vw_ShopProducts v JOIN dbo.Products p ON p.pr_id = v.pr_id
    WHERE v.pr_id = @id;
    -- 2 (exact stock is not published: only "few left" below 6)
    SELECT pv.pv_id, pv.pv_name, pv.pv_sku, pv.pv_price, pv.pv_mrp, pv.pv_is_default_yn,
           CASE WHEN pv.pv_stock > 0 THEN 'Y' ELSE 'N' END AS pv_in_stock,
           CASE WHEN pv.pv_stock > 0 AND pv.pv_stock < 6 THEN CAST(pv.pv_stock AS INT) END AS pv_few_left,
           ISNULL((SELECT x.pva_attribute AS at, x.pva_value AS av FROM dbo.ProductVariantAttributes x WHERE x.pva_variant = pv.pv_id FOR JSON PATH), '[]') AS pv_attrs
    FROM dbo.ProductVariants pv
    WHERE pv.pv_product = @id AND pv.pv_active_yn = 'Y'
    ORDER BY pv.pv_sort, pv.pv_id;
    -- 3
    SELECT DISTINCT a.at_id, a.at_name, a.at_type, a.at_sort, v.av_id, v.av_value, v.av_color, v.av_sort
    FROM dbo.ProductVariants pv
    JOIN dbo.ProductVariantAttributes x ON x.pva_variant = pv.pv_id
    JOIN dbo.Attributes a ON a.at_id = x.pva_attribute
    JOIN dbo.AttributeValues v ON v.av_id = x.pva_value
    WHERE pv.pv_product = @id AND pv.pv_active_yn = 'Y'
    ORDER BY a.at_sort, a.at_id, v.av_sort, v.av_value;
    -- 4
    SELECT pi_file, pi_alt, pi_variant, pi_credit FROM dbo.ProductImages WHERE pi_product = @id ORDER BY pi_sort, pi_id;
    -- 5
    SELECT a.at_name, STRING_AGG(v.av_value, ', ') WITHIN GROUP (ORDER BY v.av_sort) AS spec_values
    FROM dbo.ProductSpecs s
    JOIN dbo.Attributes a ON a.at_id = s.ps_attribute AND a.at_active_yn = 'Y'
    JOIN dbo.AttributeValues v ON v.av_id = s.ps_value
    WHERE s.ps_product = @id
    GROUP BY a.at_id, a.at_name, a.at_sort
    ORDER BY a.at_sort;
    -- 6
    ;WITH up AS (
        SELECT cat_id, cat_name, cat_slug, cat_parent, 0 AS d FROM dbo.Categories WHERE cat_id = @cat
        UNION ALL
        SELECT c.cat_id, c.cat_name, c.cat_slug, c.cat_parent, u.d + 1 FROM dbo.Categories c JOIN up u ON c.cat_id = u.cat_parent
    )
    SELECT cat_name, cat_slug FROM up ORDER BY d DESC OPTION (MAXRECURSION 50);
    -- 7 related: same category first, then the same parent category
    DECLARE @parent INT = (SELECT cat_parent FROM dbo.Categories WHERE cat_id = @cat);
    SELECT TOP 8 v.pr_id, v.pr_name, v.pr_slug, v.pr_brand_name, v.pr_variant, v.pr_price, v.pr_mrp, v.pr_min_price, v.pr_max_price,
           v.pr_variant_count, CASE WHEN v.pr_stock > 0 THEN 'Y' ELSE 'N' END AS pr_in_stock, v.pr_image, v.pr_image2, v.pr_image_credit,
           v.pr_featured_yn, v.pr_new_arrival_yn, v.pr_anti_tarnish_yn
    FROM dbo.vw_ShopProducts v
    LEFT JOIN dbo.Categories c ON c.cat_id = v.pr_category
    WHERE @id IS NOT NULL AND v.pr_id <> @id AND (v.pr_category = @cat OR (@parent IS NOT NULL AND (c.cat_parent = @parent OR v.pr_category = @parent)))
    ORDER BY CASE WHEN v.pr_category = @cat THEN 0 ELSE 1 END, CASE WHEN v.pr_stock > 0 THEN 0 ELSE 1 END, NEWID();
END;
GO

/* Search box suggestions. Result sets: 1 products (6), 2 categories (4), 3 brands (3). */
CREATE OR ALTER PROCEDURE dbo.shopSuggest @q NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @words TABLE (w NVARCHAR(100));
    INSERT INTO @words
    SELECT DISTINCT REPLACE(REPLACE(REPLACE(LTRIM(RTRIM(Item)), '[', '[[]'), '%', '[%]'), '_', '[_]')
    FROM dbo.SplitString(REPLACE(REPLACE(REPLACE(REPLACE(LEFT(ISNULL(@q, ''), 100), ' ', ','), CHAR(13), ','), CHAR(10), ','), CHAR(9), ','))
    WHERE LTRIM(RTRIM(Item)) <> '';
    IF NOT EXISTS (SELECT 1 FROM @words) BEGIN SELECT TOP 0 1 AS x; SELECT TOP 0 1 AS x; SELECT TOP 0 1 AS x; RETURN; END;
    DECLARE @first NVARCHAR(100) = (SELECT TOP 1 w FROM @words ORDER BY LEN(w) DESC);

    SELECT TOP 6 v.pr_name, v.pr_slug, v.pr_image, v.pr_price, v.pr_mrp, v.pr_category_name
    FROM dbo.vw_ShopProducts v
    WHERE NOT EXISTS (SELECT 1 FROM @words w
                      WHERE CONCAT(v.pr_name, ' ', v.pr_tags, ' ', v.pr_brand_name, ' ', v.pr_category_name, ' ', v.pr_code) NOT LIKE N'%' + w.w + N'%')
    ORDER BY CASE WHEN v.pr_name LIKE @first + N'%' THEN 0 WHEN v.pr_name LIKE N'%' + @first + N'%' THEN 1 ELSE 2 END,
             CASE WHEN v.pr_stock > 0 THEN 0 ELSE 1 END, v.pr_name;

    SELECT TOP 4 c.cat_name, c.cat_slug, p.cat_name AS cat_parent_name
    FROM dbo.Categories c
    LEFT JOIN dbo.Categories p ON p.cat_id = c.cat_parent
    WHERE c.cat_active_yn = 'Y' AND c.cat_show_online_yn = 'Y'
      AND NOT EXISTS (SELECT 1 FROM @words w WHERE CONCAT(c.cat_name, ' ', p.cat_name) NOT LIKE N'%' + w.w + N'%')
    ORDER BY CASE WHEN c.cat_name LIKE @first + N'%' THEN 0 ELSE 1 END, c.cat_name;

    SELECT TOP 3 m.ma_name, m.ma_slug
    FROM dbo.Make m
    WHERE m.ma_active_yn = 'Y' AND m.ma_show_online_yn = 'Y' AND m.ma_name LIKE N'%' + @first + N'%'
      AND EXISTS (SELECT 1 FROM dbo.vw_ShopProducts v WHERE v.pr_brand = m.ma_id)
    ORDER BY m.ma_name;
END;
GO

/* Current price / availability of the variants in a cart (@variants = pv_id list). Unknown / hidden variants are returned as unavailable. */
CREATE OR ALTER PROCEDURE dbo.shopGetCart @variants VARCHAR(2000)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT pv.pv_id, v.pr_id, p.pr_name, p.pr_slug, pv.pv_name, pv.pv_sku, pv.pv_price, pv.pv_mrp,
           CASE WHEN v.pr_id IS NOT NULL AND pv.pv_active_yn = 'Y' AND pv.pv_stock > 0 THEN 'Y' ELSE 'N' END AS available,
           CAST(CASE WHEN pv.pv_stock > 10 THEN 10 WHEN pv.pv_stock > 0 THEN pv.pv_stock ELSE 0 END AS INT) AS max_qty,
           p.pr_cod_yn, p.pr_gst_rate,
           COALESCE((SELECT TOP 1 i.pi_file FROM dbo.ProductImages i WHERE i.pi_product = p.pr_id AND i.pi_variant = pv.pv_id ORDER BY i.pi_sort, i.pi_id),
                    (SELECT TOP 1 i.pi_file FROM dbo.ProductImages i WHERE i.pi_product = p.pr_id ORDER BY i.pi_sort, i.pi_id)) AS image
    FROM (SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(Item)) AS INT) AS id FROM dbo.SplitString(ISNULL(@variants, ''))) ids
    JOIN dbo.ProductVariants pv ON pv.pv_id = ids.id
    JOIN dbo.Products p ON p.pr_id = pv.pv_product
    LEFT JOIN dbo.vw_ShopProducts v ON v.pr_id = p.pr_id;
END;
GO

/* sitemap.xml: visible categories and products. */
CREATE OR ALTER PROCEDURE dbo.shopGetSitemap
AS
BEGIN
    SET NOCOUNT ON;
    SELECT 'c' AS kind, cat_slug AS slug, ISNULL(cat_upd_date, cat_cre_date) AS changed
    FROM dbo.Categories WHERE cat_active_yn = 'Y' AND cat_show_online_yn = 'Y'
    UNION ALL
    SELECT 'p', v.pr_slug, ISNULL(p.pr_upd_date, p.pr_cre_date)
    FROM dbo.vw_ShopProducts v JOIN dbo.Products p ON p.pr_id = v.pr_id;
END;
GO
