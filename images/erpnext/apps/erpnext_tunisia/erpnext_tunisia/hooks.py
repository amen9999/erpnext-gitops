app_name = "erpnext_tunisia"
app_title = "ERPNext Tunisia"
app_publisher = "amen9999"
app_description = "Tunisian tax ID (matricule fiscal) checks for ERPNext"
app_license = "MIT"
required_apps = ["erpnext"]

doc_events = {
    "Customer": {"validate": "erpnext_tunisia.events.check_tax_id"},
    "Supplier": {"validate": "erpnext_tunisia.events.check_tax_id"},
}
