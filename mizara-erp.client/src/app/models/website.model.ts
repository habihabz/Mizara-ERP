// Mirrors Mizara-Erp.Server/Models/Website.cs — keep both in sync.

export interface WebSetting {
  ws_key: string;
  ws_value: string | null;
  ws_label: string;
  ws_group: string;
  ws_type: 'text' | 'textarea' | 'url' | string;
  ws_hint: string | null;
  ws_sort: number;
  ws_upd_date: string | null;
}

export class WebSlide {
  sl_id = 0;
  sl_eyebrow: string | null = '';
  sl_title = '';
  sl_subtitle: string | null = '';
  sl_button_text: string | null = '';
  sl_button_link: string | null = '';
  sl_image: string | null = null;
  sl_sort = 0;
  sl_active_yn = 'Y';
}

export class WebCollection {
  wc_id = 0;
  wc_name = '';
  wc_slug = '';
  wc_description: string | null = '';
  wc_icon: string | null = 'gem';
  wc_image: string | null = null;
  wc_sort = 0;
  wc_active_yn = 'Y';
  wc_product_count = 0;
}

export class WebProduct {
  wp_id = 0;
  wp_collection: number | null = null;
  wp_name = '';
  wp_description: string | null = '';
  wp_price: number | null = null;
  wp_old_price: number | null = null;
  wp_badge: string | null = '';
  wp_image: string | null = null;
  wp_featured_yn = 'N';
  wp_sort = 0;
  wp_active_yn = 'Y';
  wp_collection_name?: string;
  /** Units in stock shown on the website (null = not shown). */
  wp_stock: number | null = null;
  /** JSON list of WebColor. */
  wp_colors: string | null = null;
  /** Qbizo ItemID: price, MRP and stock are copied from it. */
  wp_qbizo_item: number | null = null;
  wp_synced?: string | null;
  wp_brand: string | null = null;
  /** EAN used to find the real product photo online. */
  wp_barcode: string | null = null;
  /** Credit for a photo from an open product database (shown on the website). */
  wp_image_credit: string | null = null;
}

/** Result of Website Products > Add from Qbizo, one per item. */
export interface WebImportResult {
  item_id: number;
  name: string;
  id: number;
  message: string;
  photo: string | null;
}

/** One colour option of a website product; a colour photo replaces the main photo when the colour is chosen. */
export interface WebColor {
  name: string;
  hex: string;
  image: string | null;
}

export interface WebEnquiry {
  we_id: number;
  we_name: string;
  we_phone: string | null;
  we_email: string | null;
  we_subject: string | null;
  we_message: string;
  we_product: number | null;
  we_product_name: string | null;
  we_status: 'New' | 'Replied' | 'Closed';
  we_notes: string | null;
  we_cre_date: string;
  we_upd_date: string | null;
  we_upd_by_name: string | null;
}

export interface WebImageResult {
  file_name: string;
  message: string;
}

/** Icon keys the website knows how to draw (mizara-website/js/main.js ICONS). */
export const WEB_ICONS: { key: string; label: string }[] = [
  { key: 'gem', label: 'Gem' },
  { key: 'necklace', label: 'Necklace' },
  { key: 'ring', label: 'Ring' },
  { key: 'lipstick', label: 'Lipstick' },
  { key: 'leaf', label: 'Leaf (skin care)' },
  { key: 'perfume', label: 'Perfume bottle' },
  { key: 'gift', label: 'Gift' },
  { key: 'bag', label: 'Bag' },
  { key: 'star', label: 'Star' },
];
