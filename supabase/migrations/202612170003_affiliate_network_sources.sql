-- Allow additional affiliate network/source labels in the catalogue form
alter table public.affiliate_products drop constraint if exists affiliate_products_platform_check;
alter table public.affiliate_products add constraint affiliate_products_platform_check
check (platform in ('amazon','flipkart','earnkaro','cuelinks','admitad','vcommission','cashkaro','extrape','ajio_ace','other'));