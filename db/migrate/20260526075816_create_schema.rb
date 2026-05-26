class CreateSchema < ActiveRecord::Migration[8.1]
  def change
    create_table :courses do |t|
      t.string :title,       null: false, limit: 255
      t.string :category,    null: false, limit: 100
      t.text   :description, null: false
      t.string :image_path,  limit: 500
      t.timestamps null: false
    end

    create_table :modules do |t|
      t.string  :name,       null: false, limit: 50
      t.integer :order_num,  null: false
      t.string  :image_path, limit: 500
      t.references :course, null: false, foreign_key: { on_delete: :cascade }, index: true
      t.timestamps null: false
    end

    create_table :lessons do |t|
      t.string  :name,              null: false, limit: 255
      t.integer :order_num,         null: false
      t.string  :file_path,         limit: 500
      t.string  :file_type,         limit: 10
      t.text    :content_editor
      t.text    :content_generated
      t.references :module, null: false, foreign_key: { to_table: :modules, on_delete: :cascade }
      t.timestamps null: false
    end
    add_index :lessons, [:module_id, :order_num]

    create_table :quizzes do |t|
      t.references :module, null: false, foreign_key: { to_table: :modules, on_delete: :cascade }, index: { unique: true }
      t.boolean :show_wrong_answers,   null: false, default: false
      t.boolean :show_correct_answers, null: false, default: false
      t.boolean :show_points,          null: false, default: false
      t.timestamps null: false
    end

    create_table :questions do |t|
      t.text    :statement, null: false
      t.integer :points,    null: false, default: 1
      t.integer :order_num, null: false
      t.references :quiz, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps null: false
    end
    add_index :questions, [:quiz_id, :order_num]

    create_table :alternatives do |t|
      t.text    :text,    null: false
      t.boolean :correct, null: false, default: false
      t.references :question, null: false, foreign_key: { on_delete: :cascade }, index: true
      t.timestamps null: false
    end
  end
end
