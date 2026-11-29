class RenameVotesToReactions::V20261129120000 < Avram::Migrator::Migration::V1
  def migrate : Nil
    execute "ALTER TABLE votes RENAME TO reactions"

    alter :reactions do
      rename :vote_type, :reaction_type
    end

    alter :comments do
      rename :vote_counts, :reaction_counts
    end

    alter :docs do
      rename :vote_counts, :reaction_counts
    end

    execute "ALTER SEQUENCE votes_id_seq RENAME TO reactions_id_seq"
    execute "ALTER TABLE reactions RENAME CONSTRAINT votes_pkey TO reactions_pkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT votes_user_id_fkey TO reactions_user_id_fkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT votes_comment_id_fkey TO reactions_comment_id_fkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT votes_doc_id_fkey TO reactions_doc_id_fkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT votes_doc_id_comment_id_check TO reactions_doc_id_comment_id_check"
    execute "ALTER INDEX votes_user_id_index RENAME TO reactions_user_id_index"
    execute "ALTER INDEX votes_comment_id_index RENAME TO reactions_comment_id_index"
    execute "ALTER INDEX votes_doc_id_index RENAME TO reactions_doc_id_index"
    execute "ALTER INDEX votes_vote_type_user_id_comment_id_index RENAME TO reactions_reaction_type_user_id_comment_id_index"
    execute "ALTER INDEX votes_vote_type_user_id_doc_id_index RENAME TO reactions_reaction_type_user_id_doc_id_index"
  end

  def rollback : Nil
    execute "ALTER INDEX reactions_reaction_type_user_id_doc_id_index RENAME TO votes_vote_type_user_id_doc_id_index"
    execute "ALTER INDEX reactions_reaction_type_user_id_comment_id_index RENAME TO votes_vote_type_user_id_comment_id_index"
    execute "ALTER INDEX reactions_doc_id_index RENAME TO votes_doc_id_index"
    execute "ALTER INDEX reactions_comment_id_index RENAME TO votes_comment_id_index"
    execute "ALTER INDEX reactions_user_id_index RENAME TO votes_user_id_index"
    execute "ALTER TABLE reactions RENAME CONSTRAINT reactions_doc_id_comment_id_check TO votes_doc_id_comment_id_check"
    execute "ALTER TABLE reactions RENAME CONSTRAINT reactions_doc_id_fkey TO votes_doc_id_fkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT reactions_comment_id_fkey TO votes_comment_id_fkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT reactions_user_id_fkey TO votes_user_id_fkey"
    execute "ALTER TABLE reactions RENAME CONSTRAINT reactions_pkey TO votes_pkey"
    execute "ALTER SEQUENCE reactions_id_seq RENAME TO votes_id_seq"

    alter :docs do
      rename :reaction_counts, :vote_counts
    end

    alter :comments do
      rename :reaction_counts, :vote_counts
    end

    alter :reactions do
      rename :reaction_type, :vote_type
    end

    execute "ALTER TABLE reactions RENAME TO votes"
  end
end
