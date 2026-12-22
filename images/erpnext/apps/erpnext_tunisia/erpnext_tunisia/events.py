import frappe
from frappe import _

from erpnext_tunisia.matricule_fiscal import normalize


def check_tax_id(doc, method=None):
    """Tidy up Tunisian tax IDs. An invalid one shows a warning but can be saved."""
    if not doc.tax_id:
        return
    # Suppliers have a country. Customers do not: use the country of the site.
    country = doc.get("country") or frappe.db.get_default("country")
    if country != "Tunisia":
        return

    tax_id = normalize(doc.tax_id)
    if tax_id:
        doc.tax_id = tax_id
    else:
        frappe.msgprint(
            _("Tax ID {0} does not look like a matricule fiscal (example: 1234567A/A/M/000).").format(
                frappe.bold(frappe.utils.escape_html(doc.tax_id))
            ),
            indicator="orange",
            alert=True,
        )
