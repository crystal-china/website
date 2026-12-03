class SaveContentRevision < ContentRevision::SaveOperation
  before_save do
    validate_required editor_id if new_record?
  end
end
