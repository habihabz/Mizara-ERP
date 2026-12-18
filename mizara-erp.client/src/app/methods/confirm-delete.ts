import Swal from 'sweetalert2';

/** SweetAlert2 "Delete this …?" confirmation used before every delete. Resolves true when the user confirms. */
export async function confirmDelete(what: string, name?: string): Promise<boolean> {
  const r = await Swal.fire({
    title: `Delete this ${what}?`,
    text: name || '',
    icon: 'warning',
    showCancelButton: true,
    confirmButtonText: 'Delete',
    confirmButtonColor: '#d33'
  });
  return r.isConfirmed;
}
