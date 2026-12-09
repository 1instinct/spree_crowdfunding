Deface::Override.new(
  virtual_path: 'spree/admin/shared/_main_menu',
  name: 'add_crowdfunding_menu',
  insert_bottom: 'nav',
  text: <<~ERB
    <% if can? :admin, Spree::Campaign %>
      <ul class="nav nav-sidebar border-bottom" id="sidebarCrowdfunding">
        <%= tab :campaigns, label: 'Crowdfunding', icon: 'report.svg', url: spree.admin_campaigns_path %>
      </ul>
    <% end %>
  ERB
)
