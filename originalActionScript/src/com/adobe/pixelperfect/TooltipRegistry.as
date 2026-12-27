package com.adobe.pixelperfect
{
   public class TooltipRegistry
   {
      
      private static var me:TooltipRegistry;
      
      private var tooltips:Array;
      
      public function TooltipRegistry()
      {
         super();
         this.tooltips = new Array();
      }
      
      public static function getInstance() : TooltipRegistry
      {
         if(me == null)
         {
            me = new TooltipRegistry();
         }
         return me;
      }
      
      public function add(param1:Tooltip) : void
      {
         this.tooltips.push(param1);
      }
      
      public function getAll() : Array
      {
         return this.tooltips;
      }
      
      public function remove(param1:Tooltip) : void
      {
         this.tooltips.splice(this.tooltips.indexOf(param1),1);
      }
   }
}

