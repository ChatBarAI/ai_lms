# Lesson#tavus_api_key became encrypted after some keys were saved as plain text, which
# then failed to decrypt on read. Encrypt any remaining plain-text keys in place.
class EncryptLessonTavusApiKeys < ActiveRecord::Migration[7.2]
  class MigrationLesson < ActiveRecord::Base
    self.table_name = "lessons"
    encrypts :tavus_api_key
  end

  def up
    encryptor = ActiveRecord::Encryption.encryptor
    attribute_type = MigrationLesson.type_for_attribute(:tavus_api_key)

    rows = select_rows("SELECT id, tavus_api_key FROM lessons WHERE tavus_api_key IS NOT NULL AND tavus_api_key <> ''")
    rows.each do |id, value|
      next if encryptor.encrypted?(value)

      ciphertext = attribute_type.serialize(value)
      execute("UPDATE lessons SET tavus_api_key = #{connection.quote(ciphertext)} WHERE id = #{Integer(id)}")
    end
  end

  def down
    # Encrypted keys stay readable by the app; nothing to undo.
  end
end
