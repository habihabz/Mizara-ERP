using Mizara_Erp.Server.Models;
using Mizara_Erp.Server.Repository;
using Mizara_Erp.Server.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using System.Data;

namespace Mizara_Erp.Server.Controllers
{
    [Route("api/[controller]")]
    [ApiController]
    public class CustomerController : ControllerBase
    {
        private readonly ILogger<CustomerController> logger;
        private readonly IUser iuser;
        private readonly ICustomer icustomer;

        public CustomerController(ILogger<CustomerController> _logger, IUser _iuser, ICustomer _icustomer)
        {
            logger = _logger;
            iuser = _iuser;
            icustomer = _icustomer;
        }

        [HttpPost("getCustomers")]
        [Authorize]
        public List<Customer> getCustomers()
        {
            List<Customer> customers = icustomer.getCustomers();
            return customers;
        }

        [HttpPost("deleteCustomer")]
        [Authorize]
        public DbResult deleteCustomer([FromBody] int id)
        {
            DbResult dbResult = icustomer.deleteCustomer(id);
            return dbResult;
        }

        [HttpPost("getCustomer")]
        [Authorize]
        public Customer getCustomer([FromBody] int id)
        {
            Customer customer = icustomer.getCustomer(id);
            return customer;
        }

        [HttpPost("createOrUpdateCustomer")]
        [Authorize]
        public DbResult createOrUpdateCustomer([FromBody] Customer customer)
        {
            DbResult dbResult = icustomer.createOrUpdateCustomer(customer);
            return dbResult;
        }


        [HttpPost("getCustomerList")]
        [Authorize]
        public ActionResult getCustomerList()
        {
            DataTableConvert dataTableConvert = new DataTableConvert();
            DataTable datatable = icustomer.getCustomerList();
            var list = dataTableConvert.ConvertDataTableToList(datatable);

            return Ok(list);
        }
    }
}
