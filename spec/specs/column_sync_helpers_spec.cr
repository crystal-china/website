require "../spec_helper"

describe "Column synchronization helpers" do
  it "synchronizes computed availability only when its result changes and generates consistent names" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA column_sync_condition_spec"
      AppDatabase.exec "SET LOCAL search_path TO column_sync_condition_spec"
      AppDatabase.exec "CREATE TABLE products (id bigint PRIMARY KEY, deleted_at timestamptz)"
      AppDatabase.exec "CREATE TABLE reviews (id bigint PRIMARY KEY, product_id bigint, available boolean, updated_at timestamptz DEFAULT now())"
      AppDatabase.exec "INSERT INTO products VALUES (1, NULL), (2, now())"
      AppDatabase.exec "INSERT INTO reviews (id, product_id, available) VALUES (1, 1, true), (2, 1, false), (3, 2, false)"
      migration = CreateCommentSections::V20260908095000.new
      migration.add_column_sync(
        source_table: :products,
        source_column: :deleted_at,
        target_table: :reviews,
        target_column: :available,
        source_condition: "IS NULL"
      )
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      timestamps = AppDatabase.query_all("SELECT updated_at FROM reviews ORDER BY id", as: Time)
      correct_cache_location = AppDatabase.query_one("SELECT ctid::text FROM reviews WHERE id = 2", as: String)

      AppDatabase.exec "UPDATE products SET deleted_at = now() WHERE id = 1"
      AppDatabase.query_all("SELECT available FROM reviews ORDER BY id", as: Bool).should eq([false, false, false])
      AppDatabase.query_one("SELECT ctid::text FROM reviews WHERE id = 2", as: String).should eq(correct_cache_location)

      locations = AppDatabase.query_all("SELECT ctid::text FROM reviews ORDER BY id", as: String)
      AppDatabase.exec "UPDATE products SET deleted_at = deleted_at + interval '1 minute' WHERE id = 1"
      AppDatabase.query_all("SELECT ctid::text FROM reviews ORDER BY id", as: String).should eq(locations)

      AppDatabase.exec "UPDATE products SET deleted_at = NULL WHERE id = 1"
      AppDatabase.query_all("SELECT available FROM reviews ORDER BY id", as: Bool).should eq([true, true, false])
      AppDatabase.query_all("SELECT updated_at FROM reviews ORDER BY id", as: Time).should eq(timestamps)
      AppDatabase.query_one("SELECT tgname FROM pg_trigger WHERE tgrelid = 'products'::regclass AND NOT tgisinternal", as: String).should eq("sync_products_reviews_available_after_update")

      migration.reset_prepared_statements
      migration.remove_column_sync(
        source_table: :products,
        target_table: :reviews,
        target_column: :available
      )
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      AppDatabase.query_one("SELECT count(*) FROM pg_proc WHERE pronamespace = 'column_sync_condition_spec'::regnamespace", as: Int64).should eq(0)
      AppDatabase.query_one("SELECT count(*) FROM pg_trigger WHERE tgrelid = 'products'::regclass AND NOT tgisinternal", as: Int64).should eq(0)

      AppDatabase.rollback
    end
  end

  it "copies changed values through a foreign key, supports NULL and custom keys, and removes its trigger" do
    AppDatabase.transaction do
      AppDatabase.exec "CREATE SCHEMA column_sync_helpers_spec"
      AppDatabase.exec "SET LOCAL search_path TO column_sync_helpers_spec"
      AppDatabase.exec "CREATE TABLE products (code bigint PRIMARY KEY, name text, marker integer DEFAULT 0)"
      AppDatabase.exec "CREATE TABLE reviews (id bigint PRIMARY KEY, product_code bigint, product_name text, updated_at timestamptz DEFAULT now())"
      AppDatabase.exec "INSERT INTO products (code, name) VALUES (1, 'Original'), (2, 'Other')"
      AppDatabase.exec "INSERT INTO reviews (id, product_code, product_name) VALUES (1, 1, 'Original'), (2, 1, 'Original'), (3, 2, 'Other'), (4, NULL, 'Unrelated')"
      migration = CreateCommentSections::V20260908095000.new
      migration.add_column_sync(
        source_table: :products,
        source_column: :name,
        target_table: :reviews,
        target_foreign_key: :product_code,
        target_column: :product_name,
        source_primary_key: :code
      )
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }
      timestamps = AppDatabase.query_all("SELECT updated_at FROM reviews ORDER BY id", as: Time)

      AppDatabase.exec "UPDATE products SET name = 'Renamed' WHERE code = 1"
      AppDatabase.query_all("SELECT product_name FROM reviews ORDER BY id", as: String?).should eq(["Renamed", "Renamed", "Other", "Unrelated"])
      AppDatabase.query_all("SELECT updated_at FROM reviews ORDER BY id", as: Time).should eq(timestamps)

      locations = AppDatabase.query_all("SELECT ctid::text FROM reviews ORDER BY id", as: String)
      AppDatabase.exec "UPDATE products SET name = name, marker = marker + 1 WHERE code = 1"
      AppDatabase.query_all("SELECT ctid::text FROM reviews ORDER BY id", as: String).should eq(locations)

      AppDatabase.exec "UPDATE products SET name = NULL WHERE code = 1"
      AppDatabase.query_all("SELECT product_name FROM reviews ORDER BY id", as: String?).should eq([nil, nil, "Other", "Unrelated"])

      AppDatabase.exec "UPDATE products SET name = 'Restored' WHERE code = 1"
      AppDatabase.query_all("SELECT product_name FROM reviews ORDER BY id", as: String?).should eq(["Restored", "Restored", "Other", "Unrelated"])

      migration.reset_prepared_statements
      migration.remove_column_sync(
        source_table: :products,
        target_table: :reviews,
        target_column: :product_name
      )
      migration.prepared_statements.each { |statement| AppDatabase.exec(statement) }

      AppDatabase.exec "UPDATE products SET name = 'No longer synchronized' WHERE code = 1"
      AppDatabase.query_one("SELECT product_name FROM reviews WHERE id = 1", as: String).should eq("Restored")
      AppDatabase.query_one("SELECT count(*) FROM pg_proc WHERE pronamespace = 'column_sync_helpers_spec'::regnamespace", as: Int64).should eq(0)
      AppDatabase.query_one("SELECT count(*) FROM pg_trigger WHERE tgrelid = 'products'::regclass AND NOT tgisinternal", as: Int64).should eq(0)

      AppDatabase.rollback
    end
  end
end
