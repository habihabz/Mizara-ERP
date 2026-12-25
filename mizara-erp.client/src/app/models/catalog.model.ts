// Product master (CatalogController, db/create_products.sql). Field names = SQL column names.

export const CATEGORY_ICONS = ['gem', 'necklace', 'ring', 'earring', 'bangle', 'watch', 'lipstick', 'leaf', 'perfume', 'gift', 'bag', 'star', 'heart'];
export const STOCK_TYPES = ['Adjustment', 'Stock Count', 'Purchase', 'Return', 'Damage'];
export const GST_RATES = [0, 3, 5, 12, 18, 28];

export class Category {
  cat_id = 0;
  cat_name = '';
  cat_slug = '';
  cat_parent: number | null = null;
  cat_description: string | null = null;
  cat_image: string | null = null;
  cat_icon: string | null = null;
  cat_sort = 0;
  cat_show_online_yn = 'Y';
  cat_seo_title: string | null = null;
  cat_seo_description: string | null = null;
  cat_active_yn = 'Y';
  // read-only (getCategories)
  cat_level?: number;
  cat_path?: string;
  cat_parent_name?: string;
  cat_child_count?: number;
  cat_product_count?: number;
}

export class Brand {
  ma_id = 0;
  ma_name = '';
  ma_slug = '';
  ma_logo: string | null = null;
  ma_description: string | null = null;
  ma_show_online_yn = 'Y';
  ma_sort = 0;
  ma_active_yn = 'Y';
  ma_product_count?: number;
}

export class AttributeValue {
  av_id = 0;
  av_attribute = 0;
  av_value = '';
  av_color: string | null = null;
  av_sort = 0;
  av_active_yn = 'Y';
  av_attribute_name?: string;
  av_used_count?: number;
}

export class Attribute {
  at_id = 0;
  at_name = '';
  at_type: 'text' | 'color' = 'text';
  at_filterable_yn = 'Y';
  at_sort = 0;
  at_active_yn = 'Y';
  at_value_count?: number;
  values: AttributeValue[] = [];
}

/** Row of getProducts. */
export interface ProductRow {
  pr_id: number;
  pr_code: string;
  pr_name: string;
  pr_slug: string;
  pr_category: number | null;
  pr_brand: number | null;
  pr_category_name: string | null;
  pr_brand_name: string | null;
  pr_show_online_yn: string;
  pr_featured_yn: string;
  pr_new_arrival_yn: string;
  pr_anti_tarnish_yn?: string;
  pr_active_yn: string;
  pr_variant_count: number;
  pr_min_price: number | null;
  pr_max_price: number | null;
  pr_stock: number;
  pr_low_stock_count: number;
  pr_image: string | null;
  pr_image_count: number;
}

export class ProductFilter {
  category = 0;
  brand = 0;
  status = '';
  online = '';
  search = '';
}

export class Product {
  pr_id = 0;
  pr_code: string | null = null;
  pr_name = '';
  pr_slug = '';
  pr_category: number | null = null;
  pr_brand: number | null = null;
  pr_unit: string | null = 'Nos';
  pr_short_desc: string | null = null;
  pr_description: string | null = null;
  pr_tags: string | null = null;
  pr_hsn: string | null = null;
  pr_gst_rate = 3;
  pr_weight_g: number | null = null;
  pr_length_cm: number | null = null;
  pr_width_cm: number | null = null;
  pr_height_cm: number | null = null;
  pr_show_online_yn = 'Y';
  pr_featured_yn = 'N';
  pr_new_arrival_yn = 'Y';
  pr_anti_tarnish_yn = 'N';
  pr_cod_yn = 'Y';
  pr_return_days = 7;
  pr_seo_title: string | null = null;
  pr_seo_description: string | null = null;
  pr_active_yn = 'Y';
}

export class ProductVariant {
  pv_id = 0;
  pv_sku: string | null = null;
  pv_barcode: string | null = null;
  pv_name: string | null = null;
  pv_mrp: number | null = null;
  pv_price: number | null = null;
  pv_cost: number | null = null;
  pv_stock = 0;
  pv_low_stock: number | null = null;
  pv_weight_g: number | null = null;
  pv_is_default_yn = 'N';
  pv_sort = 0;
  pv_active_yn = 'Y';
  opening_stock: number | null = null;   // new variants only
  /** attribute id -> value id (editor state; sent as attrs: [av_id…]) */
  sel: { [at_id: number]: number | null } = {};
}

export class ProductImage {
  pi_id = 0;
  pi_file = '';
  pi_alt: string | null = null;
  pi_variant: number | null = null;     // saved pv_id (read)
  variantRef: ProductVariant | null = null;   // editor: which variant row the photo belongs to
  pi_sort = 0;
  pi_credit: string | null = null;      // photo from an open product database (shown on the shop)
}

/** Result of Catalog > Products > Add from Qbizo, one per picked item. */
export interface ShopImportResult {
  item_id: number;
  name: string;
  id: number;
  message: string;
  photo: string | null;
  online: boolean;
}

export interface ProductDetail {
  product: any;
  variants: any[];
  images: any[];
  specs: any[];
}

export interface StockLedgerRow {
  stl_id: number;
  stl_date: string;
  stl_qty: number;
  stl_type: string;
  stl_ref: string | null;
  stl_balance: number;
  stl_remarks: string | null;
  stl_cre_by_name: string | null;
}
